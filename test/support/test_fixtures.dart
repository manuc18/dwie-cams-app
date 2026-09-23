import 'dart:async';

import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_engine.dart';
import 'package:dwie_cams_app/study/study_models.dart';

final Enrollment activeEnrollment = Enrollment(
  participantId: 'DWIE-P001',
  labDate: DateTime(2026, 12, 8),
  protocolVersion: '1.2',
  deploymentId: 'deployment-1',
  enrolledAt: DateTime.utc(2026, 12, 1, 2, 30),
);

Future<MemoryStudyRepository> seededRepository({
  required bool setupComplete,
}) async {
  final repository = MemoryStudyRepository();
  await repository.initialize();
  await repository.saveEnrollment(
    activeEnrollment,
    const StudyProtocolConfig.phase1(),
  );
  if (setupComplete) {
    await repository.append(
      StudyEvent.create(
        id: 'setup-complete',
        enrollment: activeEnrollment,
        type: EventType.setupCompleted,
        sourceTime: SourceTimestamp.parse('2026-12-01T07:30:00+05:30'),
        appVersion: '1.2.0',
        payload: const <String, Object?>{},
      ),
    );
  }
  return repository;
}

TimestampProvider clockAt(String value) {
  final timestamp = SourceTimestamp.parse(value);
  return () => timestamp;
}

IdProvider sequentialIds() {
  var next = 0;
  return () => 'event-${next++}';
}

Future<AppController> enrolledController({
  required SensingService sensing,
}) async {
  return AppController(
    repository: await seededRepository(setupComplete: true),
    sensingService: sensing,
    now: clockAt('2026-12-01T08:00:00+05:30'),
    newId: sequentialIds(),
    appVersion: '1.2.0',
  );
}

class CountingSensingService implements SensingService {
  CountingSensingService({this.startCompleter});

  final Completer<void>? startCompleter;
  final StreamController<CollectionHealth> _health =
      StreamController<CollectionHealth>.broadcast();
  int startCalls = 0;

  @override
  Stream<CollectionHealth> get health => _health.stream;

  @override
  Future<Map<PermissionKind, PermissionState>> permissionStates() async =>
      <PermissionKind, PermissionState>{
        for (final permission in PermissionKind.values)
          permission: PermissionState.allowed,
      };

  @override
  Future<void> request(PermissionKind permission) async {}

  @override
  Future<void> start(Enrollment enrollment) async {
    startCalls += 1;
    await startCompleter?.future;
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {
    await _health.close();
  }
}

final class ThrowingSensingService extends CountingSensingService {
  ThrowingSensingService(this.error);

  final Object error;

  @override
  Future<void> start(Enrollment enrollment) async {
    startCalls += 1;
    throw error;
  }
}
