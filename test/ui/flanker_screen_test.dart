import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/flanker.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/ui/participant/flanker_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_fixtures.dart';

void main() {
  testWidgets('rotation gate waits for Begin practice before an attempt', (
    tester,
  ) async {
    final fixture = await _readyEveningController();
    await tester.pumpWidget(
      MaterialApp(
        home: FlankerScreen(
          controller: fixture.controller,
          seed: 42,
          protocol: const FlankerProtocol(
            fixationDuration: Duration(milliseconds: 100),
            responseDeadline: Duration(milliseconds: 1500),
            practiceTrials: 1,
            scoredDuration: Duration(minutes: 3),
          ),
          lockOrientation: false,
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('flanker-start-practice')));
    await tester.pump();
    expect(
      find.text('Hold your phone steady and focus on the centre arrow.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('flanker-begin-practice')), findsOneWidget);
    expect(
      await fixture.repository.events(type: EventType.taskStarted),
      isEmpty,
    );
    await tester.pump(const Duration(seconds: 5));
    expect(find.byKey(const Key('flanker-centre-arrow')), findsNothing);
    await tester.tap(find.byKey(const Key('flanker-begin-practice')));
    await tester.pump();
    expect(
      await fixture.repository.events(type: EventType.taskStarted),
      hasLength(1),
    );
    expect(find.byKey(const Key('flanker-fixation')), findsOneWidget);
  });

  testWidgets('practice completion waits for Start task before scored trials', (
    tester,
  ) async {
    final fixture = await _readyEveningController();
    await tester.pumpWidget(
      MaterialApp(
        home: FlankerScreen(
          controller: fixture.controller,
          seed: 42,
          protocol: const FlankerProtocol(
            fixationDuration: Duration.zero,
            responseDeadline: Duration(milliseconds: 1500),
            practiceTrials: 1,
            scoredDuration: Duration(minutes: 3),
            practiceFeedback: Duration(milliseconds: 1),
          ),
          lockOrientation: false,
        ),
      ),
    );
    await _pumpUntilFlankers(tester);
    await tester.pump();
    await tester.tap(find.byKey(const Key('flanker-left-response')));
    await tester.pump(const Duration(milliseconds: 2));
    expect(find.text('Practice complete'), findsOneWidget);
    expect(find.byKey(const Key('flanker-start-task')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.byKey(const Key('flanker-centre-arrow')), findsNothing);
    expect(
      await fixture.repository.events(type: EventType.flankerCompleted),
      isEmpty,
    );
    await tester.tap(find.byKey(const Key('flanker-start-task')));
    await tester.pump();
    expect(find.byKey(const Key('flanker-fixation')), findsOneWidget);
  });

  testWidgets('renders all five equal, static arrows at the same onset', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(640, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final fixture = await _readyEveningController();
    await tester.pumpWidget(
      MaterialApp(
        home: FlankerScreen(
          controller: fixture.controller,
          seed: 42,
          protocol: _protocol(),
          lockOrientation: false,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Arrow matching instructions'), findsOneWidget);
    expect(
      await fixture.repository.events(type: EventType.taskStarted),
      isEmpty,
    );
    await _pumpUntilFlankers(tester);

    final cells = <Finder>[
      for (var index = 0; index < 5; index++)
        find.byKey(Key('flanker-arrow-cell-$index')),
    ];
    for (final cell in cells) {
      expect(cell, findsOneWidget);
      expect(tester.getSize(cell), const Size(48, 48));
    }
    expect(find.byKey(const Key('flanker-centre-arrow')), findsOneWidget);
    expect(find.byKey(const Key('flanker-arrow-0')), findsOneWidget);
    expect(find.byKey(const Key('flanker-arrow-4')), findsOneWidget);
    expect(find.textContaining('← ←'), findsNothing);
  });

  testWidgets('uses landscape while mounted and restores orientations', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          calls.add(call);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final fixture = await _readyEveningController();
    await tester.pumpWidget(
      MaterialApp(
        home: FlankerScreen(
          controller: fixture.controller,
          seed: 42,
          protocol: _protocol(),
        ),
      ),
    );
    await tester.pump();
    expect(calls, isEmpty);
    await tester.tap(find.byKey(const Key('flanker-start-practice')));
    await tester.pump();
    expect(calls.first.arguments, <String>[
      'DeviceOrientation.landscapeLeft',
      'DeviceOrientation.landscapeRight',
    ]);

    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump();
    expect((calls.last.arguments! as List<Object?>).length, 4);
  });

  testWidgets('transient inactive during rotation does not freeze the trial', (
    tester,
  ) async {
    final fixture = await _readyEveningController();
    await tester.pumpWidget(
      MaterialApp(
        home: FlankerScreen(
          controller: fixture.controller,
          seed: 42,
          protocol: const FlankerProtocol(
            fixationDuration: Duration(milliseconds: 100),
            responseDeadline: Duration(milliseconds: 1500),
            practiceTrials: 1,
            scoredDuration: Duration(minutes: 3),
          ),
          lockOrientation: false,
          previewMode: true,
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('flanker-start-practice')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('flanker-begin-practice')));
    await tester.pump();
    expect(find.byKey(const Key('flanker-fixation')), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const Key('flanker-centre-arrow')), findsOneWidget);
  });

  testWidgets('a backgrounded attempt offers a way back to Today', (
    tester,
  ) async {
    final fixture = await _readyEveningController();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => FlankerScreen(
                    controller: fixture.controller,
                    seed: 42,
                    protocol: _protocol(),
                    lockOrientation: false,
                  ),
                ),
              ),
              child: const Text('Today'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('flanker-start-practice')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('flanker-begin-practice')));
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Flanker interrupted'), findsOneWidget);
    expect(
      await fixture.repository.events(type: EventType.taskAborted),
      hasLength(1),
    );
    expect(
      await fixture.repository.events(type: EventType.flankerCompleted),
      isEmpty,
    );
    await tester.tap(find.byKey(const Key('flanker-return')));
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsOneWidget);
  });

  testWidgets('shows practice progress as responses advance', (tester) async {
    final fixture = await _readyEveningController();
    await tester.pumpWidget(
      MaterialApp(
        home: FlankerScreen(
          controller: fixture.controller,
          seed: 42,
          protocol: const FlankerProtocol(
            fixationDuration: Duration.zero,
            responseDeadline: Duration(milliseconds: 1500),
            practiceTrials: 2,
            scoredDuration: Duration(minutes: 3),
            practiceFeedback: Duration(milliseconds: 1),
          ),
          lockOrientation: false,
          previewMode: true,
        ),
      ),
    );

    await _pumpUntilFlankers(tester);
    await tester.pump();
    expect(
      find.text('Practice 1 of 2 · focus on the centre arrow'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('flanker-left-response')));
    await tester.pump();
    expect(
      find.text('Practice 2 of 2 · focus on the centre arrow'),
      findsOneWidget,
    );
  });

  testWidgets('starts RT at simultaneous arrow onset', (tester) async {
    final fixture = await _readyEveningController();
    var monotonicMs = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: FlankerScreen(
          controller: fixture.controller,
          seed: 42,
          protocol: _protocol(),
          lockOrientation: false,
          monotonicNowMs: () => monotonicMs,
        ),
      ),
    );
    await _pumpUntilFlankers(tester);
    monotonicMs = 750;
    await tester.tap(find.byKey(const Key('flanker-left-response')));
    await tester.pump();
    await tester.pump(const Duration(minutes: 3));
    final completed = await fixture.repository.events(
      type: EventType.flankerCompleted,
    );
    expect(completed, hasLength(1));
    final trials = completed.single.payload['trials']! as List<Object?>;
    final trial = (trials.first! as Map<Object?, Object?>)
        .cast<String, Object?>();
    expect(trial['response_ms'], 750);
    expect(trial['flanker_onset_monotonic_ms'], 0);
    expect(trial['stimulus_onset_monotonic_ms'], 0);
    expect(trial['inter_trial_interval_ms'], 0);
  });

  testWidgets(
    'shows fixation initially and throughout the inter-trial interval',
    (tester) async {
      final fixture = await _readyEveningController();
      await tester.pumpWidget(
        MaterialApp(
          home: FlankerScreen(
            controller: fixture.controller,
            seed: 42,
            protocol: const FlankerProtocol(
              fixationDuration: Duration(milliseconds: 100),
              responseDeadline: Duration(milliseconds: 1500),
              practiceTrials: 0,
              scoredDuration: Duration(minutes: 3),
            ),
            lockOrientation: false,
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('flanker-start-practice')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('flanker-begin-practice')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('flanker-start-task')));
      await tester.pump();
      expect(find.byKey(const Key('flanker-fixation')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const Key('flanker-left-response')));
      await tester.pump();
      expect(find.byKey(const Key('flanker-fixation')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 99));
      expect(find.byKey(const Key('flanker-fixation')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.byKey(const Key('flanker-centre-arrow')), findsOneWidget);
    },
  );

  testWidgets('records an omission only at the 1500 ms deadline', (
    tester,
  ) async {
    final fixture = await _readyEveningController();
    await tester.pumpWidget(
      MaterialApp(
        home: FlankerScreen(
          controller: fixture.controller,
          seed: 42,
          protocol: const FlankerProtocol(
            fixationDuration: Duration(milliseconds: 100),
            responseDeadline: Duration(milliseconds: 1500),
            practiceTrials: 0,
            scoredDuration: Duration(minutes: 3),
          ),
          lockOrientation: false,
        ),
      ),
    );
    await _pumpUntilFlankers(tester);
    await tester.pump(const Duration(milliseconds: 1499));
    expect(find.byKey(const Key('flanker-centre-arrow')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.byKey(const Key('flanker-fixation')), findsOneWidget);
    await tester.pump(const Duration(minutes: 3));
    await tester.pump();
    final completed = await fixture.repository.events(
      type: EventType.flankerCompleted,
    );
    expect(completed, hasLength(1));
    final trials = completed.single.payload['trials']! as List<Object?>;
    final trial = (trials.first! as Map<Object?, Object?>)
        .cast<String, Object?>();
    expect(trial['omitted'], isTrue);
    expect(trial['response_ms'], 1500);
  });

  testWidgets('rejects a tap at the deadline even if its timer is delayed', (
    tester,
  ) async {
    final fixture = await _readyEveningController();
    var monotonicMs = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: FlankerScreen(
          controller: fixture.controller,
          seed: 42,
          protocol: _protocol(),
          lockOrientation: false,
          monotonicNowMs: () => monotonicMs,
        ),
      ),
    );
    await _pumpUntilFlankers(tester);
    monotonicMs = 1500;
    await tester.tap(find.byKey(const Key('flanker-left-response')));
    await tester.pump();
    await tester.pump(const Duration(minutes: 3));
    final completed = await fixture.repository.events(
      type: EventType.flankerCompleted,
    );
    final trials = completed.single.payload['trials']! as List<Object?>;
    final first = (trials.first! as Map<Object?, Object?>)
        .cast<String, Object?>();
    expect(first['omitted'], isTrue);
    expect(first['response_ms'], 1500);
  });

  testWidgets('does not start another row after the timer ends in fixation', (
    tester,
  ) async {
    final fixture = await _readyEveningController();
    await tester.pumpWidget(
      MaterialApp(
        home: FlankerScreen(
          controller: fixture.controller,
          seed: 42,
          protocol: const FlankerProtocol(
            fixationDuration: Duration(milliseconds: 100),
            responseDeadline: Duration(milliseconds: 1500),
            practiceTrials: 0,
            scoredDuration: Duration(milliseconds: 150),
          ),
          lockOrientation: false,
        ),
      ),
    );
    await _pumpUntilFlankers(tester);
    await tester.tap(find.byKey(const Key('flanker-left-response')));
    await tester.pump();
    expect(find.byKey(const Key('flanker-fixation')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    final completed = await fixture.repository.events(
      type: EventType.flankerCompleted,
    );
    expect(completed, hasLength(1));
    expect(completed.single.payload['scored_trial_count'], 1);
  });

  testWidgets('runs until three minutes and finishes an in-flight trial', (
    tester,
  ) async {
    final fixture = await _readyEveningController();
    await tester.pumpWidget(
      MaterialApp(
        home: FlankerScreen(
          controller: fixture.controller,
          seed: 42,
          protocol: const FlankerProtocol(
            fixationDuration: Duration(milliseconds: 20),
            responseDeadline: Duration(milliseconds: 1500),
            practiceTrials: 0,
            scoredDuration: Duration(milliseconds: 100),
          ),
          lockOrientation: false,
        ),
      ),
    );
    await _pumpUntilFlankers(tester);
    expect(find.text('Flanker · 3 minutes'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('flanker-centre-arrow')), findsOneWidget);
    await tester.tap(find.byKey(const Key('flanker-left-response')));
    await tester.pump();

    final completed = await fixture.repository.events(
      type: EventType.flankerCompleted,
    );
    expect(completed, hasLength(1));
    expect(completed.single.payload['scored_trial_count'], 1);
    expect(completed.single.payload['trials'], hasLength(1));
    expect(
      completed.single.payload['generator_version'],
      'flanker-sequence-v4',
    );
    expect(
      (completed.single.payload['congruent_trial_count'] as int) +
          (completed.single.payload['incongruent_trial_count'] as int),
      1,
    );
  });

  testWidgets('does not stop at the old 50-trial or proposed 80-trial count', (
    tester,
  ) async {
    final fixture = await _readyEveningController();
    await tester.pumpWidget(
      MaterialApp(
        home: FlankerScreen(
          controller: fixture.controller,
          seed: 42,
          protocol: _protocol(),
          lockOrientation: false,
        ),
      ),
    );
    await _pumpUntilFlankers(tester);
    for (var index = 0; index < 81; index++) {
      expect(find.byKey(const Key('flanker-centre-arrow')), findsOneWidget);
      await tester.tap(find.byKey(const Key('flanker-left-response')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(find.text('Flanker · 3 minutes'), findsOneWidget);
    expect(
      await fixture.repository.events(type: EventType.flankerCompleted),
      isEmpty,
    );
  });
}

FlankerProtocol _protocol() => const FlankerProtocol(
  fixationDuration: Duration.zero,
  responseDeadline: Duration(milliseconds: 1500),
  practiceTrials: 0,
  scoredDuration: Duration(minutes: 3),
);

Future<void> _pumpUntilFlankers(WidgetTester tester) async {
  if (find.byKey(const Key('flanker-start-practice')).evaluate().isNotEmpty) {
    await tester.tap(find.byKey(const Key('flanker-start-practice')));
    await tester.pump();
  }
  if (find.byKey(const Key('flanker-begin-practice')).evaluate().isNotEmpty) {
    await tester.tap(find.byKey(const Key('flanker-begin-practice')));
    await tester.pump();
  }
  if (find.byKey(const Key('flanker-start-task')).evaluate().isNotEmpty) {
    await tester.tap(find.byKey(const Key('flanker-start-task')));
  }
  for (var attempt = 0; attempt < 10; attempt++) {
    await tester.pump(const Duration(milliseconds: 10));
    if (find.byKey(const Key('flanker-arrow-0')).evaluate().isNotEmpty) return;
  }
  fail('Flanker stage did not appear.');
}

Future<({AppController controller, MemoryStudyRepository repository})>
_readyEveningController() async {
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
  return (controller: controller, repository: repository);
}
