import '../storage/study_repository.dart';
import '../study/study_models.dart';

abstract interface class NativeSensingSource {
  Future<void> startMonitor(String deploymentId, DateTime start, DateTime end);
  Future<Map<String, Object?>> readMonitor();
  Future<void> acknowledgeMonitor(String run, int sequence);
  Future<void> stopMonitor();
}

/// Native records stay queued until the whole batch is durably encrypted.
/// Process death can lose unacknowledged RAM records; run IDs prevent filling
/// that interruption with inferred screen time or steps after restart.
final class NativeSensingCollector {
  NativeSensingCollector({
    required this.repository,
    required this.source,
    required this.enrollment,
    required this.appVersion,
    required this.start,
    required this.end,
    required this.now,
  });
  static const provenance = 'android_sensing_monitor_v1';
  final StudyRepository repository;
  final NativeSensingSource source;
  final Enrollment enrollment;
  final String appVersion;
  final DateTime start, end;
  final DateTime Function() now;
  final Set<String> _seen = {};
  Future<void>? _pending;
  DateTime? _openedAt, lastHeartbeatAt, lastSampleAt;
  Map<String, Object?> status = {};
  String? errorCode;
  bool _initialized = false;
  bool _monitorStarted = false;
  int _reportedDrops = 0;
  bool _screenGapPending = false;

  Future<void> begin() async {
    if (!_initialized) {
      final repo = repository;
      if (repo is StudyControlReader) {
        _seen.addAll(await (repo as StudyControlReader).eventIds());
      } else {
        for (final event in await repository.events()) {
          if (event.id.startsWith('native:')) _seen.add(event.id);
        }
      }
      _initialized = true;
    }
    await source.startMonitor(enrollment.deploymentId, start, end);
    _monitorStarted = true;
    _openedAt ??= now().toUtc();
    await collect();
  }

  Future<void> collect() =>
      _pending ??= _collect().whenComplete(() => _pending = null);

  Future<void> _collect() async {
    try {
      for (var batch = 0; batch < 32; batch++) {
        final response = await source.readMonitor();
        status = response;
        final run = response['run_id'];
        final records = response['events'];
        if (run is! String || run.isEmpty || records is! List) {
          throw StateError('Invalid native monitor response');
        }
        final events = <StudyEvent>[];
        var ack = 0;
        DateTime? heartbeat, sample;
        var priorSequence = 0;
        final dropped = response['dropped_events'] as int? ?? 0;
        if (dropped > _reportedDrops) _screenGapPending = true;
        var breakScreenContinuity = _screenGapPending;
        for (final raw in records) {
          if (raw is! Map) throw StateError('Invalid monitor record');
          final sequence = raw['sequence'];
          final ms = raw['timestamp_ms'];
          final offset = raw['offset_minutes'];
          final data = raw['payload'];
          final kind = raw['kind'];
          if (sequence is! int ||
              sequence <= priorSequence ||
              ms is! int ||
              offset is! int ||
              offset.abs() > 840 ||
              data is! Map) {
            throw StateError('Invalid monitor sample');
          }
          priorSequence = sequence;
          ack = sequence;
          final time = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
          // Never backfill an invalid timestamp, even from a delayed native queue.
          if (time.isBefore(start) ||
              !time.isBefore(end) ||
              time.isAfter(now().toUtc().add(const Duration(minutes: 1)))) {
            throw StateError('Native sample outside consent or clock bounds');
          }
          final type = switch (kind) {
            'screen' => EventType.screen,
            'steps' => EventType.steps,
            'heartbeat' => EventType.collectionHealth,
            _ => throw StateError('Unsupported native sensing kind'),
          };
          final payload = Map<String, Object?>.from(data);
          if (type == EventType.screen &&
              !{'on', 'off', 'unlocked'}.contains(payload['state'])) {
            throw StateError('Invalid native screen state');
          }
          if (type == EventType.steps) {
            final counter = payload['steps_since_reboot'];
            if (counter is! int || counter < 0) {
              throw StateError('Invalid step counter');
            }
          }
          payload['sensing_provenance'] = provenance;
          payload['monitor_run_id'] = run;
          payload['native_sequence'] = sequence;
          if (type == EventType.screen && breakScreenContinuity) {
            payload['continuity_gap'] = true;
            breakScreenContinuity = false;
          }
          if (type == EventType.collectionHealth) {
            payload['status'] = 'heartbeat';
            if (heartbeat == null || time.isAfter(heartbeat)) heartbeat = time;
          } else if (sample == null || time.isAfter(sample)) {
            sample = time;
          }
          final id = 'native:${enrollment.deploymentId}:$run:$sequence';
          if (_seen.contains(id)) continue;
          final wall = time
              .add(Duration(minutes: offset))
              .toIso8601String()
              .replaceFirst('Z', '');
          final sign = offset < 0 ? '-' : '+';
          final zone =
              '${(offset.abs() ~/ 60).toString().padLeft(2, '0')}:${(offset.abs() % 60).toString().padLeft(2, '0')}';
          events.add(
            StudyEvent.create(
              id: id,
              enrollment: enrollment,
              type: type,
              sourceTime: SourceTimestamp.parse('$wall$sign$zone'),
              appVersion: appVersion,
              payload: payload,
            ),
          );
        }
        if (events.isNotEmpty) {
          final repo = repository;
          if (repo is! SensingBatchRepository) {
            throw StateError('Atomic sensing storage is required');
          }
          await (repo as SensingBatchRepository).appendSensingBatch(events);
          _seen.addAll(events.map((event) => event.id));
        }
        // A failed ack retries existing IDs rather than inserting duplicates.
        if (ack > 0) await source.acknowledgeMonitor(run, ack);
        _reportedDrops = dropped;
        _screenGapPending = breakScreenContinuity;
        if (heartbeat != null &&
            (lastHeartbeatAt == null || heartbeat.isAfter(lastHeartbeatAt!))) {
          lastHeartbeatAt = heartbeat;
        }
        if (sample != null &&
            (lastSampleAt == null || sample.isAfter(lastSampleAt!))) {
          lastSampleAt = sample;
        }
        errorCode = dropped > 0 ? 'native_buffer_overflow' : null;
        if ((response['pending_count'] as int? ?? records.length) <=
            records.length) {
          return;
        }
      }
      throw StateError('Native queue could not drain');
    } on Object {
      errorCode = 'native_sensing_unavailable';
      rethrow;
    }
  }

  String? healthCode() {
    if (errorCode != null) return errorCode;
    if (status['screen_listener_registered'] == false) {
      return 'screen_listener_unavailable';
    }
    if (status['step_sensor_available'] == false) {
      return 'step_sensor_unsupported';
    }
    if (status['step_listener_registered'] == false) {
      return 'step_listener_unavailable';
    }
    final clock = now().toUtc();
    final reference = lastHeartbeatAt ?? _openedAt;
    if (reference != null &&
        clock.difference(reference) > const Duration(minutes: 10)) {
      return 'native_heartbeat_stale';
    }
    if (status['step_reading_observed'] == false &&
        _openedAt != null &&
        clock.difference(_openedAt!) > const Duration(minutes: 2)) {
      return 'step_counter_waiting';
    }
    return null;
  }

  Future<void> stop() async {
    if (!_monitorStarted) return;
    await _pending;
    await source.stopMonitor();
    await collect();
    _monitorStarted = false;
  }
}
