import '../study/study_models.dart';

abstract interface class StudyRepository {
  Future<void> initialize();

  Future<void> saveEnrollment(
    Enrollment enrollment,
    StudyProtocolConfig protocol,
  );

  Future<Enrollment?> loadEnrollment();

  Future<StudyProtocolConfig?> loadProtocol();

  Future<void> append(StudyEvent event);

  Future<List<StudyEvent>> events({EventType? type});

  Future<RepositorySnapshot> snapshot();

  Future<String> archiveAndReset();

  Future<void> close();
}

/// Lightweight reads for task/UI state; full events remain available for export.
abstract interface class StudyControlReader {
  Future<List<StudyEvent>> studyEvents();
  Future<Set<String>> eventIds();
  Future<int> eventCount();
}

Future<List<StudyEvent>> loadStudyEvents(StudyRepository repository) =>
    repository is StudyControlReader
    ? (repository as StudyControlReader).studyEvents()
    : repository.events();

/// Commits sensing records and their checkpoint together, or changes nothing.
/// Duplicate IDs, including duplicates within a batch, reject the whole batch.
abstract interface class SensingBatchRepository {
  Future<void> appendSensingBatch(List<StudyEvent> events);
}

final class RepositorySnapshot {
  const RepositorySnapshot({
    required this.enrollment,
    required this.protocol,
    required this.events,
  });

  final Enrollment? enrollment;
  final StudyProtocolConfig? protocol;
  final List<StudyEvent> events;

  int get recordCount => events.length;
}

final class DuplicateEventException implements Exception {
  const DuplicateEventException(this.eventId);

  final String eventId;

  @override
  String toString() => 'Duplicate event: $eventId';
}

final class MemoryStudyRepository
    implements StudyRepository, SensingBatchRepository {
  Enrollment? _enrollment;
  StudyProtocolConfig? _protocol;
  final List<StudyEvent> _events = <StudyEvent>[];

  @override
  Future<void> initialize() async {}

  @override
  Future<void> saveEnrollment(
    Enrollment enrollment,
    StudyProtocolConfig protocol,
  ) async {
    _enrollment = enrollment;
    _protocol = protocol;
  }

  @override
  Future<Enrollment?> loadEnrollment() async => _enrollment;

  @override
  Future<StudyProtocolConfig?> loadProtocol() async => _protocol;

  @override
  Future<void> append(StudyEvent event) async {
    if (_events.any((StudyEvent existing) => existing.id == event.id)) {
      throw DuplicateEventException(event.id);
    }
    _events.add(event);
  }

  @override
  Future<void> appendSensingBatch(List<StudyEvent> events) async {
    final ids = _events.map((event) => event.id).toSet();
    for (final event in events) {
      if (!ids.add(event.id)) throw DuplicateEventException(event.id);
    }
    _events.addAll(events);
  }

  @override
  Future<List<StudyEvent>> events({EventType? type}) async =>
      List<StudyEvent>.unmodifiable(
        type == null
            ? _events
            : _events.where((StudyEvent event) => event.type == type),
      );

  @override
  Future<RepositorySnapshot> snapshot() async => RepositorySnapshot(
    enrollment: _enrollment,
    protocol: _protocol,
    events: await events(),
  );

  @override
  Future<String> archiveAndReset() async {
    final deployment = _enrollment?.deploymentId ?? 'empty';
    _enrollment = null;
    _protocol = null;
    _events.clear();
    return 'memory://archive/$deployment';
  }

  @override
  Future<void> close() async {}
}
