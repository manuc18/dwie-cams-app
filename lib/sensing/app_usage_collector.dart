import '../storage/study_repository.dart';
import '../study/study_models.dart';

typedef AppUsageReader =
    Future<Map<String, Object?>> Function({
      required DateTime start,
      required DateTime end,
      required DateTime consentStart,
    });

/// Stores exact foreground segments and their query checkpoint atomically.
/// Android day-bucket usage statistics are deliberately never accepted here.
final class AppUsageCollector {
  AppUsageCollector({
    required this.repository,
    required this.enrollment,
    required this.appVersion,
    required this.reader,
    required this.start,
    required this.end,
    required this.now,
  });
  static const provenance = 'android_usage_events_v2';
  static const categories = {
    'game',
    'audio',
    'video',
    'image',
    'social',
    'news',
    'maps',
    'productivity',
    'other',
  };
  final StudyRepository repository;
  final Enrollment enrollment;
  final String appVersion;
  final AppUsageReader reader;
  final DateTime start, end;
  final DateTime Function() now;
  DateTime? _cursor;
  Future<void>? _pending;

  Future<void> collect() =>
      _pending ??= _collect().whenComplete(() => _pending = null);
  Future<void> flush() async {
    await _pending;
  }

  Future<void> _collect() async {
    final clock = now().toUtc();
    // Android UsageEvents timestamps have millisecond precision. Round consent
    // inward and keep every query, validation and checkpoint on that grid.
    final consent = DateTime.fromMillisecondsSinceEpoch(
      (start.microsecondsSinceEpoch + 999) ~/ 1000,
      isUtc: true,
    );
    final until = DateTime.fromMillisecondsSinceEpoch(
      (clock.isBefore(end) ? clock : end).millisecondsSinceEpoch,
      isUtc: true,
    );
    if (!until.isAfter(consent)) return;
    final batchRepository = repository;
    if (batchRepository is! SensingBatchRepository) {
      throw StateError('Atomic sensing batches are required.');
    }
    if (_cursor == null) {
      var cursor = consent;
      for (final event in await repository.events(
        type: EventType.collectionHealth,
      )) {
        if (event.deploymentId != enrollment.deploymentId ||
            event.payload['status'] != 'app_usage_checkpoint' ||
            event.payload['usage_provenance'] != provenance ||
            event.payload['checkpoint_committed'] != true) {
          continue;
        }
        final candidate = DateTime.tryParse(
          event.payload['interval_end']?.toString() ?? '',
        )?.toUtc();
        if (candidate != null && candidate.isAfter(cursor)) cursor = candidate;
      }
      _cursor = cursor;
    }
    var from = _cursor!;
    if (!until.isAfter(from)) return;
    final batch = <StudyEvent>[];
    final oldest = until.subtract(const Duration(hours: 24));
    if (from.isBefore(oldest)) {
      batch.add(
        _checkpoint(
          from,
          oldest,
          'unavailable',
          oldest.difference(from).inMilliseconds,
        ),
      );
      from = oldest;
    }
    final result = await reader(
      start: from,
      end: until,
      consentStart: consent,
    ).timeout(const Duration(seconds: 30));
    final segments = result['segments'];
    final unknown = result['unknown_ms'];
    final coverage = result['coverage_state'];
    final windowMs = until.difference(from).inMilliseconds;
    if (segments is! List ||
        unknown is! int ||
        unknown < 0 ||
        unknown > windowMs ||
        (coverage != 'observed' && coverage != 'partial') ||
        (coverage == 'observed' && unknown != 0)) {
      throw const FormatException('Malformed minimized usage response');
    }
    var lastEnd = from.millisecondsSinceEpoch;
    var observedMs = 0;
    for (final raw in segments) {
      if (raw is! Map) throw const FormatException('Malformed usage segment');
      final first = raw['start_ms'],
          last = raw['end_ms'],
          category = raw['category'];
      if (first is! int ||
          last is! int ||
          category is! String ||
          !categories.contains(category) ||
          first < from.millisecondsSinceEpoch ||
          first < lastEnd ||
          last <= first ||
          last > until.millisecondsSinceEpoch) {
        throw const FormatException(
          'Overlapping or out-of-bounds usage segment',
        );
      }
      // Only the explicitly minimized schema is accepted across Android IPC.
      if (raw.keys.any(
        (key) => !const {'start_ms', 'end_ms', 'category'}.contains(key),
      )) {
        throw const FormatException('Unexpected usage field');
      }
      lastEnd = last;
      observedMs += last - first;
      final segmentStart = DateTime.fromMillisecondsSinceEpoch(
        first,
        isUtc: true,
      );
      final segmentEnd = DateTime.fromMillisecondsSinceEpoch(last, isUtc: true);
      final seconds = (last - first) / 1000;
      final key =
          '${segmentStart.microsecondsSinceEpoch}:${segmentEnd.microsecondsSinceEpoch}:$category';
      batch.add(
        StudyEvent.create(
          id: 'usage:${enrollment.deploymentId}:$key',
          enrollment: enrollment,
          type: EventType.appUsage,
          sourceTime: SourceTimestamp.fromDateTime(segmentEnd),
          appVersion: appVersion,
          payload: {
            'category': category,
            'category_source': 'android_application_info_v1',
            'duration_seconds': seconds,
            'interval_start': segmentStart.toIso8601String(),
            'interval_end': segmentEnd.toIso8601String(),
            'interval_key': key,
            'usage_provenance': provenance,
          },
        ),
      );
    }
    if (observedMs + unknown > windowMs) {
      throw const FormatException('Usage exceeds observable interval');
    }
    batch.add(_checkpoint(from, until, coverage as String, unknown));
    await (batchRepository as SensingBatchRepository).appendSensingBatch(batch);
    _cursor = until;
  }

  StudyEvent _checkpoint(
    DateTime from,
    DateTime until,
    String coverage,
    int unknownMs,
  ) => StudyEvent.create(
    id: 'usage-checkpoint:${enrollment.deploymentId}:${until.microsecondsSinceEpoch}',
    enrollment: enrollment,
    type: EventType.collectionHealth,
    sourceTime: SourceTimestamp.fromDateTime(until),
    appVersion: appVersion,
    payload: {
      'status': 'app_usage_checkpoint',
      'usage_provenance': provenance,
      'interval_start': from.toUtc().toIso8601String(),
      'interval_end': until.toUtc().toIso8601String(),
      'coverage_state': coverage,
      'unknown_ms': unknownMs,
      'checkpoint_committed': true,
    },
  );
}
