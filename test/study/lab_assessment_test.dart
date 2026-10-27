import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/lab_assessment.dart';
import 'package:dwie_cams_app/study/post_task_rating_instrument.dart';
import 'package:dwie_cams_app/study/pss10_instrument.dart';
import 'package:dwie_cams_app/study/study_engine.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/study/vas_f_instrument.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Enrollment enrollment;
  late MemoryStudyRepository repository;
  late SourceTimestamp now;
  late int nextId;

  Future<StudyEngine> build(String timestamp) async {
    now = SourceTimestamp.parse(timestamp);
    final engine = StudyEngine(
      enrollment: enrollment,
      protocol: const StudyProtocolConfig.phase1(),
      repository: repository,
      now: () => now,
      newId: () => 'lab-event-${nextId++}',
      appVersion: '1.2.0',
    );
    await engine.initialize();
    return engine;
  }

  setUp(() async {
    enrollment = Enrollment(
      participantId: 'DWIE-P001',
      labDate: DateTime(2026, 12, 8),
      protocolVersion: '1.2',
      deploymentId: 'deployment-1',
      enrolledAt: DateTime.utc(2026, 12, 1),
    );
    repository = MemoryStudyRepository();
    await repository.initialize();
    await repository.saveEnrollment(
      enrollment,
      const StudyProtocolConfig.phase1(),
    );
    nextId = 1;
  });

  test(
    'enforces the complete pre experiment post sequence on lab day',
    () async {
      final engine = await build('2026-12-08T09:00:00+05:30');
      expect(engine.labAssessment.stage, LabWorkflowStage.locked);
      await engine.startLabSession();
      expect(engine.labAssessment.stage, LabWorkflowStage.prePss10);

      await engine.submitLabPss10(_pss());
      expect(engine.labAssessment.stage, LabWorkflowStage.preVasF);
      await engine.submitLabVasF(_vas(LabAssessmentPhase.preExperiment));
      expect(engine.labAssessment.stage, LabWorkflowStage.experiment);

      await engine.endLabExperiment();
      expect(engine.labAssessment.stage, LabWorkflowStage.postVasF);
      await engine.submitLabVasF(_vas(LabAssessmentPhase.postExperiment));
      expect(engine.labAssessment.stage, LabWorkflowStage.complete);
      expect(engine.snapshot.labStarted, isTrue);
      expect(engine.snapshot.labEnded, isTrue);

      expect(
        await repository.events(type: EventType.pss10Submitted),
        hasLength(1),
      );
      expect(
        await repository.events(type: EventType.vasFSubmitted),
        hasLength(2),
      );
      expect(
        await repository.events(type: EventType.labExperimentStarted),
        hasLength(1),
      );
      expect(
        await repository.events(type: EventType.labExperimentEnded),
        hasLength(1),
      );
    },
  );

  test(
    'rejects access off lab day, post before pre, and duplicate submissions',
    () async {
      var engine = await build('2026-12-07T09:00:00+05:30');
      await expectLater(engine.startLabSession(), throwsStateError);

      engine = await build('2026-12-08T09:00:00+05:30');
      await engine.startLabSession();
      await expectLater(
        engine.submitLabVasF(_vas(LabAssessmentPhase.postExperiment)),
        throwsStateError,
      );
      await engine.submitLabPss10(_pss());
      await expectLater(engine.submitLabPss10(_pss()), throwsStateError);
      await engine.submitLabVasF(_vas(LabAssessmentPhase.preExperiment));
      await expectLater(
        engine.submitLabVasF(_vas(LabAssessmentPhase.preExperiment)),
        throwsStateError,
      );
    },
  );

  test(
    'keeps one stable lab session id and reconstructs after restart',
    () async {
      var engine = await build('2026-12-08T09:00:00+05:30');
      await engine.startLabSession();
      await engine.submitLabPss10(_pss());
      await engine.submitLabVasF(_vas(LabAssessmentPhase.preExperiment));
      final sessionId = engine.labAssessment.labSessionId;
      expect(sessionId, 'lab-deployment-1');

      engine = await build('2026-12-08T11:00:00+05:30');
      expect(engine.labAssessment.stage, LabWorkflowStage.experiment);
      expect(engine.labAssessment.labSessionId, sessionId);
      final labEvents = (await repository.events()).where(
        (event) => event.labSessionId != null,
      );
      expect(labEvents, isNotEmpty);
      expect(
        labEvents.every((event) => event.labSessionId == sessionId),
        isTrue,
      );
    },
  );

  test('protocol 1.5 requires first experiment and post-task rating', () async {
    enrollment = Enrollment(
      participantId: enrollment.participantId,
      labDate: enrollment.labDate,
      protocolVersion: '1.5',
      deploymentId: enrollment.deploymentId,
      enrolledAt: enrollment.enrolledAt,
    );
    await repository.saveEnrollment(
      enrollment,
      const StudyProtocolConfig.phase1(),
    );
    var engine = await build('2026-12-08T09:00:00+05:30');
    await engine.startLabSession();
    await engine.submitLabPss10(_pss());
    expect(engine.labAssessment.stage, LabWorkflowStage.firstExperiment);
    await expectLater(
      engine.submitLabVasF(_vas(LabAssessmentPhase.preExperiment)),
      throwsStateError,
    );
    await engine.endFirstLabExperiment();
    expect(engine.labAssessment.stage, LabWorkflowStage.postTaskRating);
    engine = await build('2026-12-08T10:00:00+05:30');
    expect(engine.labAssessment.stage, LabWorkflowStage.postTaskRating);
    await engine.submitLabPostTaskRating(_postTask());
    expect(engine.labAssessment.stage, LabWorkflowStage.preVasF);
    await engine.submitLabVasF(_vas(LabAssessmentPhase.preExperiment));
    expect(engine.labAssessment.stage, LabWorkflowStage.experiment);
    await engine.endLabExperiment();
    await engine.submitLabVasF(_vas(LabAssessmentPhase.postExperiment));
    expect(engine.labAssessment.stage, LabWorkflowStage.complete);
    expect(
      await repository.events(type: EventType.postTaskRatingSubmitted),
      hasLength(1),
    );
  });

  test('protocol 1.4 upgrade is durable and blocked after lab start', () async {
    enrollment = Enrollment(
      participantId: enrollment.participantId,
      labDate: enrollment.labDate,
      protocolVersion: '1.4',
      deploymentId: enrollment.deploymentId,
      enrolledAt: enrollment.enrolledAt,
    );
    await repository.saveEnrollment(
      enrollment,
      const StudyProtocolConfig.phase1(),
    );
    var engine = await build('2026-12-07T09:00:00+05:30');
    expect(engine.canUpgradeLabProtocol, isTrue);
    await engine.upgradeLabProtocol();
    expect(engine.effectiveProtocolVersion, '1.5');
    engine = await build('2026-12-08T09:00:00+05:30');
    expect(engine.effectiveProtocolVersion, '1.5');
    expect(engine.canUpgradeLabProtocol, isFalse);
    await engine.startLabSession();
    await engine.submitLabPss10(_pss());
    expect(engine.labAssessment.stage, LabWorkflowStage.firstExperiment);
    await expectLater(engine.upgradeLabProtocol(), throwsStateError);
    expect(
      await repository.events(type: EventType.labProtocolUpgraded),
      hasLength(1),
    );
  });

  test('started protocol 1.4 lab keeps its original order', () async {
    enrollment = Enrollment(
      participantId: enrollment.participantId,
      labDate: enrollment.labDate,
      protocolVersion: '1.4',
      deploymentId: enrollment.deploymentId,
      enrolledAt: enrollment.enrolledAt,
    );
    await repository.saveEnrollment(
      enrollment,
      const StudyProtocolConfig.phase1(),
    );
    final engine = await build('2026-12-08T09:00:00+05:30');
    await engine.startLabSession();
    expect(engine.canUpgradeLabProtocol, isFalse);
    await engine.submitLabPss10(_pss());
    expect(engine.labAssessment.stage, LabWorkflowStage.preVasF);
  });
}

Pss10Response _pss() =>
    Pss10Response(<int, int>{for (var item = 1; item <= 10; item++) item: 2});

VasFResponse _vas(LabAssessmentPhase phase) => VasFResponse(
  phase: phase,
  responses: <int, int>{for (var item = 1; item <= 18; item++) item: 50},
);

PostTaskRatingResponse _postTask() => PostTaskRatingResponse(<int, int>{
  for (var item = 1; item <= 5; item++) item: 2,
});
