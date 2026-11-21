import 'dart:io';

import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/export/study_export_service.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/cbi_s_instrument.dart';
import 'package:dwie_cams_app/study/ema_instrument.dart';
import 'package:dwie_cams_app/study/lab_assessment.dart';
import 'package:dwie_cams_app/study/post_task_rating_instrument.dart';
import 'package:dwie_cams_app/study/pss10_instrument.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/study/task_schedule.dart';
import 'package:dwie_cams_app/study/vas_f_instrument.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'participant protocol survives degraded access, restart, scheduled batteries, lab flow, and export',
    (WidgetTester tester) async {
      final repository = MemoryStudyRepository();
      final clock = _MutableClock('2026-12-01T08:00:00+05:30');
      final exportDirectory = await Directory.systemTemp.createTemp(
        'dwie-participant-protocol-',
      );
      addTearDown(() async {
        if (await exportDirectory.exists()) {
          await exportDirectory.delete(recursive: true);
        }
      });

      var nextId = 0;
      AppController controllerFor(FakeSensingService sensing) => AppController(
        repository: repository,
        sensingService: sensing,
        now: clock.call,
        newId: () => 'integration-${nextId++}',
        appVersion: '1.3.0',
      );

      final degradedSensing = FakeSensingService(
        permissions: <PermissionKind, PermissionState>{
          PermissionKind.notifications: PermissionState.needsSetup,
          PermissionKind.physicalActivity: PermissionState.needsSetup,
          PermissionKind.usageAccess: PermissionState.needsSetup,
          PermissionKind.batteryOptimization: PermissionState.allowed,
        },
      );
      var controller = controllerFor(degradedSensing);
      await controller.initialize();
      await controller.enroll(
        participantId: 'DWIE-P001',
        labDate: DateTime(2026, 12, 8),
        protocolVersion: StudySchema.protocolVersion,
      );
      await controller.completeSetup();

      expect(degradedSensing.isStarted, isFalse);
      expect(controller.setupComplete, isFalse);
      for (final kind in PermissionKind.values) {
        degradedSensing.permissions[kind] = PermissionState.allowed;
      }
      await controller.completeSetup();
      expect(controller.setupComplete, isTrue);

      await controller.submitEma(_ema(EmaPeriod.morning));
      final interruptedAttempt = await controller.startAssessment(
        TaskKind.pvt,
        EmaPeriod.morning,
      );
      expect(interruptedAttempt, isNotEmpty);
      await controller.shutdown();

      final recoveredSensing = FakeSensingService();
      controller = controllerFor(recoveredSensing);
      await controller.initialize();
      expect(
        controller.currentBatteryProgress(EmaPeriod.morning).tasks.last.state,
        BatteryTaskState.interrupted,
      );
      final morningPvt = await controller.startAssessment(
        TaskKind.pvt,
        EmaPeriod.morning,
      );
      await controller.completeAssessment(
        TaskKind.pvt,
        EmaPeriod.morning,
        attemptId: morningPvt,
        payload: const <String, Object?>{'valid_trials': 20},
      );
      expect(
        controller.currentBatteryProgress(EmaPeriod.morning).isComplete,
        isTrue,
      );

      clock.set('2026-12-01T19:00:00+05:30');
      await controller.submitEma(_ema(EmaPeriod.evening));
      final eveningPvt = await controller.startAssessment(
        TaskKind.pvt,
        EmaPeriod.evening,
      );
      await controller.completeAssessment(
        TaskKind.pvt,
        EmaPeriod.evening,
        attemptId: eveningPvt,
        payload: const <String, Object?>{'valid_trials': 20},
      );
      await controller.submitCbiS(
        CbiSResponse(<int, int>{
          for (var item = 1; item <= 25; item++) item: 3,
        }),
      );
      expect(
        controller.currentBatteryProgress(EmaPeriod.evening).isComplete,
        isTrue,
      );

      clock.set('2026-12-02T19:00:00+05:30');
      await controller.submitEma(_ema(EmaPeriod.evening));
      final flanker = await controller.startAssessment(
        TaskKind.flanker,
        EmaPeriod.evening,
      );
      await controller.completeAssessment(
        TaskKind.flanker,
        EmaPeriod.evening,
        attemptId: flanker,
        payload: const <String, Object?>{
          'scored_trials': 50,
          'correct_trials': 46,
        },
      );
      final dayTwoPvt = await controller.startAssessment(
        TaskKind.pvt,
        EmaPeriod.evening,
      );
      await controller.completeAssessment(
        TaskKind.pvt,
        EmaPeriod.evening,
        attemptId: dayTwoPvt,
        payload: const <String, Object?>{'valid_trials': 20},
      );
      expect(
        controller.currentBatteryProgress(EmaPeriod.evening).isComplete,
        isTrue,
      );

      clock.set('2026-12-08T09:00:00+05:30');
      expect(controller.labAssessment!.stage, LabWorkflowStage.locked);
      await controller.startLabSession();
      await controller.submitLabPss10(
        Pss10Response(<int, int>{
          for (final item in Pss10Instrument.items) item.number: 2,
        }),
      );
      await controller.endFirstLabExperiment();
      await controller.submitLabPostTaskRating(
        PostTaskRatingResponse(<int, int>{
          for (var item = 1; item <= 5; item++) item: 2,
        }),
      );
      await controller.submitLabVasF(
        VasFResponse(
          phase: LabAssessmentPhase.preExperiment,
          responses: <int, int>{
            for (final item in VasFInstrument.items) item.number: 40,
          },
        ),
      );
      await controller.endLabExperiment();
      await controller.submitLabVasF(
        VasFResponse(
          phase: LabAssessmentPhase.postExperiment,
          responses: <int, int>{
            for (final item in VasFInstrument.items) item.number: 60,
          },
        ),
      );
      expect(controller.labAssessment!.stage, LabWorkflowStage.complete);

      final exporter = StudyExportService(exportDirectory: exportDirectory);
      final exportPath = await exporter.createExport(
        await controller.repositorySnapshot(),
        password: 'correct horse battery staple',
      );
      final verified = await exporter.verifyExport(
        exportPath,
        password: 'correct horse battery staple',
      );

      expect(verified.manifest['schema_version'], StudySchema.currentVersion);
      expect(
        verified.files.keys,
        containsAll(<String>{
          'tables/ema.csv',
          'tables/pvt_sessions.csv',
          'tables/flanker_sessions.csv',
          'tables/cbi_s_scores.csv',
          'tables/pss10_scores.csv',
          'tables/vas_f_scores.csv',
          'tables/lab_timeline.csv',
          'tables/sensing_coverage.csv',
        }),
      );
      await controller.shutdown();
    },
  );
}

EmaResponse _ema(EmaPeriod period) => EmaResponse(
  period: period,
  scores: <String, int>{
    for (final question in EmaInstrument.forPeriod(period).questions)
      question.id: 4,
  },
);

final class _MutableClock {
  _MutableClock(String value) : _value = SourceTimestamp.parse(value);

  SourceTimestamp _value;

  SourceTimestamp call() => _value;

  void set(String value) => _value = SourceTimestamp.parse(value);
}
