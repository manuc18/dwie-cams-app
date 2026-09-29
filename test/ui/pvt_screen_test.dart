import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/pvt.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/ui/participant/pvt_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/test_fixtures.dart';

void main() {
  testWidgets(
    'practice ends at a gate and scored timing waits for Start task',
    (tester) async {
      final fixture = await _readyMorningController();
      await tester.pumpWidget(
        MaterialApp(
          home: PvtScreen(
            controller: fixture.controller,
            period: EmaPeriod.morning,
            protocol: const PvtProtocol(
              practiceDuration: Duration(milliseconds: 1),
              scoredDuration: Duration(seconds: 1),
              minimumDelay: Duration.zero,
              maximumDelay: Duration.zero,
              responseTimeout: Duration(seconds: 30),
              lapseThresholdMs: 355,
            ),
            lockOrientation: false,
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('pvt-start-practice')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.text('Practice complete'), findsOneWidget);
      expect(find.byKey(const Key('pvt-start-task')), findsOneWidget);
      await tester.pump(const Duration(seconds: 35));
      expect(
        await fixture.repository.events(type: EventType.pvtCompleted),
        isEmpty,
      );
      expect(find.byKey(const Key('pvt-counter')), findsNothing);
      await tester.tap(find.byKey(const Key('pvt-start-task')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.byKey(const Key('pvt-counter')), findsOneWidget);
    },
  );

  testWidgets('separates the fixed stimulus panel from the PRESS control', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final fixture = await _readyMorningController();
    final controller = fixture.controller;

    await tester.pumpWidget(
      MaterialApp(
        home: PvtScreen(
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
    );
    await tester.pump();
    expect(find.text('PVT-B instructions'), findsOneWidget);
    expect(
      await fixture.repository.events(type: EventType.taskStarted),
      isEmpty,
    );
    await tester.tap(find.byKey(const Key('pvt-start-practice')));
    await tester.pump();

    final panel = find.byKey(const Key('pvt-stimulus-panel'));
    final responseArea = find.byKey(const Key('pvt-response-area'));
    expect(tester.getSize(panel), const Size(240, 140));
    expect(tester.getSize(responseArea), const Size(120, 120));
    expect(tester.getCenter(panel).dx, closeTo(200, 0.5));
    expect(tester.getCenter(responseArea).dx, closeTo(200, 0.5));
    expect(tester.getCenter(panel).dx, tester.getCenter(responseArea).dx);
    expect(tester.getCenter(panel).dy, lessThan(320));
    expect(find.widgetWithText(FilledButton, 'PRESS'), findsOneWidget);
    final pressLabel = tester.widget<Text>(find.text('PRESS'));
    expect(pressLabel.maxLines, 1);
    expect(pressLabel.softWrap, isFalse);
    expect(
      find.ancestor(of: panel, matching: find.byType(InkWell)),
      findsNothing,
    );
    final decoration = tester.widget<Container>(panel).decoration;
    expect(
      decoration,
      isA<BoxDecoration>().having(
        (value) => value.color,
        'panel color',
        Colors.black,
      ),
    );
    final box = decoration as BoxDecoration;
    expect(box.border, isA<Border>());
    expect((box.border! as Border).top.width, 4);
    expect((box.border! as Border).top.color, const Color(0xFF8B0000));
  });

  testWidgets('runs practice before a scored PVT completion', (tester) async {
    final fixture = await _readyMorningController();
    final controller = fixture.controller;
    final repository = fixture.repository;
    await tester.pumpWidget(
      MaterialApp(
        home: PvtScreen(
          controller: controller,
          period: EmaPeriod.morning,
          protocol: const PvtProtocol(
            practiceDuration: Duration(milliseconds: 1),
            scoredDuration: Duration(milliseconds: 2),
            minimumDelay: Duration.zero,
            maximumDelay: Duration.zero,
            responseTimeout: Duration(milliseconds: 20),
            lapseThresholdMs: 355,
          ),
          lockOrientation: false,
        ),
      ),
    );
    await tester.pump();
    expect(await repository.events(type: EventType.taskStarted), isEmpty);
    await tester.tap(find.byKey(const Key('pvt-start-practice')));
    await tester.pump();
    expect(find.textContaining('Practice'), findsOneWidget);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 5));
    }
    expect(await repository.events(type: EventType.taskStarted), hasLength(1));
  });

  testWidgets('retains a ten-second response as a scored lapse', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final fixture = await _readyMorningController();
    var monotonicMs = 0;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(padding: const EdgeInsets.symmetric(horizontal: 20)),
          child: child!,
        ),
        home: PvtScreen(
          controller: fixture.controller,
          period: EmaPeriod.morning,
          protocol: _singleTrialProtocol(),
          lockOrientation: false,
          monotonicNowMs: () => monotonicMs,
        ),
      ),
    );
    await _reachScoredStimulus(tester);
    final panelWidth = tester
        .getSize(find.byKey(const Key('pvt-stimulus-panel')))
        .width;
    final responseWidth = tester
        .getSize(find.byKey(const Key('pvt-response-area')))
        .width;

    monotonicMs = 10000;
    await tester.pump(const Duration(seconds: 10));
    await tester.tap(find.byKey(const Key('pvt-response-button')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    final completed = await fixture.repository.events(
      type: EventType.pvtCompleted,
    );
    expect(completed, hasLength(1));
    final trials = completed.single.payload['trials']! as List<Object?>;
    final trial = (trials.single! as Map<Object?, Object?>)
        .cast<String, Object?>();
    expect(trial['classification'], 'lapse');
    expect(trial['response_ms'], 10000);
    expect(trial['response_monotonic_ms'], isA<int>());
    expect(completed.single.payload['response_timeout_ms'], 30000);
    final presentation =
        (completed.single.payload['presentation']! as Map<Object?, Object?>)
            .cast<String, Object?>();
    expect(presentation['version'], 'dwie-pvtb-mobile-v2');
    expect(presentation['stimulus_panel_height_dp'], 140);
    expect(presentation['stimulus_panel_width_dp'], panelWidth);
    expect(presentation['response_target_size_dp'], responseWidth);
    expect(presentation['task_width_dp'], 280);
    expect(presentation['panel_to_response_gap_dp'], 32);
    expect(presentation['group_vertical_offset_dp'], -24);
  });

  testWidgets('records an omission only after the response timeout', (
    tester,
  ) async {
    final fixture = await _readyMorningController();
    var monotonicMs = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: PvtScreen(
          controller: fixture.controller,
          period: EmaPeriod.morning,
          protocol: _singleTrialProtocol(),
          lockOrientation: false,
          monotonicNowMs: () => monotonicMs,
        ),
      ),
    );
    await _reachScoredStimulus(tester);

    monotonicMs = 29000;
    await tester.pump(const Duration(seconds: 29));
    expect(
      await fixture.repository.events(type: EventType.pvtCompleted),
      isEmpty,
    );
    monotonicMs = 30000;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    final completed = await fixture.repository.events(
      type: EventType.pvtCompleted,
    );
    expect(completed, hasLength(1));
    final trials = completed.single.payload['trials']! as List<Object?>;
    final trial = (trials.single! as Map<Object?, Object?>)
        .cast<String, Object?>();
    expect(trial['classification'], 'omission');
    expect(trial['response_ms'], 30000);
  });
}

PvtProtocol _singleTrialProtocol() => const PvtProtocol(
  practiceDuration: Duration(milliseconds: 1),
  scoredDuration: Duration(milliseconds: 1),
  minimumDelay: Duration.zero,
  maximumDelay: Duration.zero,
  responseTimeout: Duration(seconds: 30),
  lapseThresholdMs: 355,
);

Future<void> _reachScoredStimulus(WidgetTester tester) async {
  if (find.byKey(const Key('pvt-start-practice')).evaluate().isNotEmpty) {
    await tester.tap(find.byKey(const Key('pvt-start-practice')));
  }
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
  expect(find.byKey(const Key('pvt-start-task')), findsOneWidget);
  await tester.tap(find.byKey(const Key('pvt-start-task')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump();
  expect(find.byKey(const Key('pvt-counter')), findsOneWidget);
}

Future<({AppController controller, MemoryStudyRepository repository})>
_readyMorningController() async {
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
  return (controller: controller, repository: repository);
}
