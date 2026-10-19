import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/app/dwie_app.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/pvt.dart';
import 'package:dwie_cams_app/study/lab_assessment.dart';
import 'package:dwie_cams_app/study/pss10_instrument.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/ui/participant/cbi_s_screen.dart';
import 'package:dwie_cams_app/ui/participant/participant_home_screen.dart';
import 'package:dwie_cams_app/ui/participant/flanker_screen.dart';
import 'package:dwie_cams_app/ui/participant/pvt_screen.dart';
import 'package:dwie_cams_app/ui/participant/pss10_screen.dart';
import 'package:dwie_cams_app/ui/participant/vas_f_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_fixtures.dart';

void main() {
  testWidgets('participant Today screen fits a compact Android viewport', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = MemoryStudyRepository();
    await repository.initialize();
    final enrollment = Enrollment(
      participantId: 'DWIE-P001',
      labDate: DateTime(2026, 12, 8),
      protocolVersion: '1.0',
      deploymentId: 'visual-fixture',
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
    final controller = AppController(
      repository: repository,
      sensingService: FakeSensingService(),
      now: () => SourceTimestamp.parse('2026-12-01T09:00:00+05:30'),
      newId: () => 'event-${id++}',
      appVersion: '1.0.0',
    );
    await controller.initialize();

    await tester.pumpWidget(DwieApp(controller: controller));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      find.byType(ParticipantHomeScreen),
      matchesGoldenFile('goldens/participant_today_360x640.png'),
    );
    controller.dispose();
  });

  testWidgets('PVT-B controls fit a compact Android viewport', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = await seededRepository(setupComplete: true);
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

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 640),
            textScaler: TextScaler.linear(1.3),
          ),
          child: PvtScreen(
            controller: controller,
            period: EmaPeriod.morning,
            protocol: const PvtProtocol(
              practiceDuration: Duration(hours: 1),
              scoredDuration: Duration(hours: 1),
              minimumDelay: Duration(hours: 1),
              maximumDelay: Duration(hours: 1),
              responseTimeout: Duration(seconds: 30),
              lapseThresholdMs: 355,
            ),
            lockOrientation: false,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('pvt-start-practice')));
    await tester.tap(find.byKey(const Key('pvt-start-practice')));
    await tester.pump();

    expect(tester.takeException(), isNull);
    final panel = find.byKey(const Key('pvt-stimulus-panel'));
    final button = find.byKey(const Key('pvt-response-button'));
    expect(panel, findsOneWidget);
    expect(button, findsOneWidget);
    expect(tester.getCenter(panel).dx, closeTo(180, 0.5));
    expect(tester.getCenter(button).dx, closeTo(180, 0.5));
    expect(tester.widget<Text>(find.text('PRESS')).maxLines, 1);
  });

  testWidgets('Flanker controls fit a compact landscape Android viewport', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(640, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = await seededRepository(setupComplete: true);
    final controller = AppController(
      repository: repository,
      sensingService: FakeSensingService(),
      now: clockAt('2026-12-02T19:00:00+05:30'),
      newId: sequentialIds(),
      appVersion: '1.2.0',
    );
    await controller.initializeCore();
    await controller.submitEma(
      EmaResponse(
        period: EmaPeriod.evening,
        scores: const <String, int>{
          'mental_demand_day': 4,
          'stress_day': 4,
          'mental_fatigue_now': 4,
          'emotional_drain_after_activities': 4,
          'detachment_from_work_study': 4,
        },
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(640, 360),
            textScaler: TextScaler.linear(1.3),
          ),
          child: FlankerScreen(
            controller: controller,
            seed: 42,
            lockOrientation: false,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('flanker-start-practice')));
    await tester.tap(find.byKey(const Key('flanker-start-practice')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('flanker-begin-practice')));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('flanker-left-response')), findsOneWidget);
    expect(find.byKey(const Key('flanker-right-response')), findsOneWidget);
  });

  testWidgets('lab questionnaires remain reachable on a compact viewport', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = AppController(
      repository: await seededRepository(setupComplete: true),
      sensingService: FakeSensingService(),
      now: clockAt('2026-12-08T09:00:00+05:30'),
      newId: sequentialIds(),
      appVersion: '1.2.0',
    );
    await controller.initializeCore();
    await controller.startLabSession();
    const media = MediaQueryData(
      size: Size(360, 640),
      textScaler: TextScaler.linear(1.3),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: media,
          child: Pss10Screen(controller: controller),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Continue'), findsOneWidget);
    expect(find.byKey(const Key('pss-bottom-navigation')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await controller.submitLabPss10(
      Pss10Response(<int, int>{for (var item = 1; item <= 10; item++) item: 2}),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: media,
          child: VasFScreen(
            controller: controller,
            phase: LabAssessmentPhase.preExperiment,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Continue'), findsOneWidget);
    expect(find.byKey(const Key('vas-bottom-navigation')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CBI-S pages remain usable on a compact Android viewport', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = AppController(
      repository: await seededRepository(setupComplete: true),
      sensingService: FakeSensingService(),
      now: clockAt('2026-12-08T19:00:00+05:30'),
      newId: sequentialIds(),
      appVersion: '1.2.0',
    );
    await controller.initializeCore();

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 640),
            textScaler: TextScaler.linear(1.3),
          ),
          child: CbiSScreen(controller: controller, startAttempt: false),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Questions 1–3 of 25'), findsOneWidget);
    expect(find.byKey(const Key('response-slider')), findsWidgets);
    await tester.scrollUntilVisible(
      find.byKey(const Key('cbi-response-3')),
      120,
    );
    expect(find.byKey(const Key('cbi-response-3')), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Continue'), findsOneWidget);
  });
}
