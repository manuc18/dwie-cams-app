import 'dart:async';

import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_fixtures.dart';

void main() {
  test('sensing failure does not fail core initialization', () async {
    final controller = AppController(
      repository: await seededRepository(setupComplete: true),
      sensingService: ThrowingSensingService(StateError('wake lock missing')),
      now: clockAt('2026-12-01T08:00:00+05:30'),
      newId: sequentialIds(),
      appVersion: '1.2.0',
    );

    await controller.initializeCore();
    await controller.initializeBackgroundServices();

    expect(controller.isInitialized, isTrue);
    expect(controller.enrollment, activeEnrollment);
    expect(
      controller.collectionHealth.state,
      CollectionHealthState.attentionNeeded,
    );
    expect(controller.collectionHealth.code, 'foreground_service_start_failed');
  });

  test('concurrent collection retries perform one sensing start', () async {
    final pendingStart = Completer<void>();
    final sensing = CountingSensingService(startCompleter: pendingStart);
    final controller = await enrolledController(sensing: sensing);
    await controller.initializeCore();
    await controller.refreshPermissions();

    final retries = <Future<void>>[
      controller.retryCollection(),
      controller.retryCollection(),
    ];
    await Future<void>.delayed(Duration.zero);
    expect(sensing.startCalls, 1);
    pendingStart.complete();
    await Future.wait(retries);
  });

  test(
    'upgrades stored protocol metadata before writing schema 4 events',
    () async {
      final repository = MemoryStudyRepository();
      await repository.initialize();
      const legacyProtocol = StudyProtocolConfig(
        baselineDays: 7,
        followUpDays: 7,
        morningStart: StudyTime(7, 0),
        morningEnd: StudyTime(11, 0),
        eveningStart: StudyTime(18, 0),
        eveningEnd: StudyTime(22, 0),
        schemaVersion: 2,
      );
      await repository.saveEnrollment(activeEnrollment, legacyProtocol);
      await repository.append(
        StudyEvent.create(
          id: 'legacy-event',
          enrollment: activeEnrollment,
          type: EventType.setupCompleted,
          sourceTime: SourceTimestamp.parse('2026-12-01T07:30:00+05:30'),
          appVersion: '1.1.0',
          schemaVersion: 2,
          payload: const <String, Object?>{},
        ),
      );
      final controller = AppController(
        repository: repository,
        sensingService: FakeSensingService(),
        now: clockAt('2026-12-01T08:00:00+05:30'),
        newId: sequentialIds(),
        appVersion: '1.2.0',
      );

      await controller.initializeCore();
      await controller.submitEma(
        EmaResponse(
          period: EmaPeriod.morning,
          scores: const <String, int>{
            'mental_fatigue_now': 4,
            'stress_now': 4,
            'emotional_drain_now': 4,
            'sleep_quality_last_night': 4,
            'capability_for_demands_today': 4,
          },
        ),
      );

      expect((await repository.loadProtocol())!.schemaVersion, 4);
      expect((await repository.events()).first.schemaVersion, 2);
      expect((await repository.events()).last.schemaVersion, 4);
    },
  );

  test(
    'does not start sensing until required activity access is ready',
    () async {
      final sensing = FakeSensingService(
        permissions: <PermissionKind, PermissionState>{
          for (final kind in PermissionKind.values)
            kind: PermissionState.allowed,
          PermissionKind.physicalActivity: PermissionState.needsSetup,
        },
      );
      final controller = await enrolledController(sensing: sensing);

      await controller.initialize();

      expect(sensing.isStarted, isFalse);
      expect(
        controller.collectionHealth.state,
        CollectionHealthState.attentionNeeded,
      );
      expect(controller.collectionHealth.code, 'activity_permission_required');
    },
  );

  test('usage access remains optional for sensing startup', () async {
    final sensing = FakeSensingService(
      permissions: <PermissionKind, PermissionState>{
        for (final kind in PermissionKind.values) kind: PermissionState.allowed,
        PermissionKind.usageAccess: PermissionState.needsSetup,
      },
    );
    final controller = await enrolledController(sensing: sensing);

    await controller.initialize();

    expect(sensing.isStarted, isTrue);
    expect(controller.collectionHealth.state, CollectionHealthState.collecting);
  });
}
