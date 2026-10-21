import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'recovers enrollment, EMA state, and collection intent after restart',
    () async {
      final repository = MemoryStudyRepository();
      await repository.initialize();
      final enrollment = Enrollment(
        participantId: 'DWIE-P001',
        labDate: DateTime(2026, 12, 8),
        protocolVersion: '1.0',
        deploymentId: 'deployment-1',
        enrolledAt: DateTime.utc(2026, 12, 1),
      );
      await repository.saveEnrollment(
        enrollment,
        const StudyProtocolConfig.phase1(),
      );
      await repository.append(
        StudyEvent.create(
          id: 'setup',
          enrollment: enrollment,
          type: EventType.setupCompleted,
          sourceTime: SourceTimestamp.parse('2026-12-01T07:00:00+05:30'),
          appVersion: '1.0.0',
          payload: const <String, Object?>{},
        ),
      );
      var id = 0;
      AppController build(FakeSensingService sensing) => AppController(
        repository: repository,
        sensingService: sensing,
        now: () => SourceTimestamp.parse('2026-12-01T09:00:00+05:30'),
        newId: () => 'event-${id++}',
        appVersion: '1.0.0',
      );

      final firstSensing = FakeSensingService();
      final first = build(firstSensing);
      await first.initialize();
      await first.submitEma(
        EmaResponse(
          period: EmaPeriod.morning,
          scores: <String, int>{
            'mental_fatigue_now': 4,
            'stress_now': 3,
            'emotional_drain_now': 5,
            'sleep_quality_last_night': 7,
            'capability_for_demands_today': 6,
          },
        ),
      );
      await first.shutdown();
      final beforeRestart = await repository.events();

      final recoveredSensing = FakeSensingService();
      final recovered = build(recoveredSensing);
      await recovered.initialize();

      expect(recovered.enrollment, enrollment);
      expect(recovered.currentPhase, StudyPhase.baseline);
      expect(recovered.snapshot!.completedEmaPeriods, <EmaPeriod>{
        EmaPeriod.morning,
      });
      expect(recovered.setupComplete, isTrue);
      expect(recoveredSensing.isStarted, isTrue);
      final afterRestart = (await recovered.repositorySnapshot()).events;
      expect(
        afterRestart.map((event) => event.id),
        containsAll(beforeRestart.map((event) => event.id)),
      );
      bool isStudyResponse(StudyEvent event) =>
          event.type != EventType.collectionHealth &&
          event.type != EventType.permissionChanged;
      expect(
        afterRestart
            .where(isStudyResponse)
            .map((event) => event.toJson())
            .toList(),
        beforeRestart
            .where(isStudyResponse)
            .map((event) => event.toJson())
            .toList(),
      );
      await recovered.shutdown();
    },
  );
}
