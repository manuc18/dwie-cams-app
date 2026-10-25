import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/ema_instrument.dart';
import 'package:dwie_cams_app/study/study_engine.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/study/task_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Enrollment enrollment;
  late MemoryStudyRepository repository;
  late SourceTimestamp currentTime;
  late int nextId;
  late StudyEngine engine;

  Future<void> buildEngine(String timestamp) async {
    currentTime = SourceTimestamp.parse(timestamp);
    engine = StudyEngine(
      enrollment: enrollment,
      protocol: const StudyProtocolConfig.phase1(),
      repository: repository,
      now: () => currentTime,
      newId: () => 'event-${nextId++}',
      appVersion: '1.0.0',
    );
    await engine.initialize();
  }

  setUp(() async {
    enrollment = Enrollment(
      participantId: 'DWIE-P001',
      labDate: DateTime(2026, 12, 8),
      protocolVersion: '1.0',
      deploymentId: 'deployment-1',
      enrolledAt: DateTime.utc(2026, 12, 1, 3, 30),
    );
    repository = MemoryStudyRepository();
    await repository.initialize();
    await repository.saveEnrollment(
      enrollment,
      const StudyProtocolConfig.phase1(),
    );
    nextId = 1;
  });

  test('accepts a valid open EMA and makes the submission immutable', () async {
    await buildEngine('2026-12-01T08:00:00+05:30');
    final response = EmaResponse(
      period: EmaPeriod.morning,
      scores: const <String, int>{
        'mental_fatigue_now': 4,
        'stress_now': 3,
        'emotional_drain_now': 5,
        'sleep_quality_last_night': 7,
        'capability_for_demands_today': 6,
      },
    );

    await engine.submitEma(response);

    expect(engine.snapshot.completedEmaPeriods, <EmaPeriod>{EmaPeriod.morning});
    await expectLater(
      engine.submitEma(response),
      throwsA(isA<ImmutableSubmissionException>()),
    );
    expect(await repository.events(type: EventType.emaSubmitted), hasLength(1));
    final stored = (await repository.events(
      type: EventType.emaSubmitted,
    )).single;
    expect(stored.schemaVersion, StudySchema.currentVersion);
    expect(stored.payload['responses'], response.scores);
  });

  test(
    'rejects EMA after the window and values outside one to seven',
    () async {
      await buildEngine('2026-12-01T11:01:00+05:30');

      await expectLater(
        engine.submitEma(
          EmaResponse(
            period: EmaPeriod.morning,
            scores: const <String, int>{
              'mental_fatigue_now': 4,
              'stress_now': 3,
              'emotional_drain_now': 5,
              'sleep_quality_last_night': 7,
              'capability_for_demands_today': 6,
            },
          ),
        ),
        throwsA(isA<EmaWindowClosedException>()),
      );

      currentTime = SourceTimestamp.parse('2026-12-01T18:30:00+05:30');
      await expectLater(
        engine.submitEma(
          EmaResponse(
            period: EmaPeriod.evening,
            scores: const <String, int>{
              'mental_demand_day': 11,
              'stress_day': 3,
              'mental_fatigue_now': 5,
              'emotional_drain_after_activities': 7,
              'detachment_from_work_study': 2,
            },
          ),
        ),
        throwsA(isA<InvalidEmaResponseException>()),
      );
    },
  );

  test('requires exactly the selected period question identifiers', () async {
    await buildEngine('2026-12-01T19:00:00+05:30');

    await expectLater(
      engine.submitEma(
        EmaResponse(
          period: EmaPeriod.evening,
          scores: const <String, int>{
            'mental_demand_day': 4,
            'stress_day': 3,
            'mental_fatigue_now': 5,
            'emotional_drain_after_activities': 7,
          },
        ),
      ),
      throwsA(isA<InvalidEmaResponseException>()),
    );

    await expectLater(
      engine.submitEma(
        EmaResponse(
          period: EmaPeriod.evening,
          scores: const <String, int>{
            'mental_demand_day': 4,
            'stress_day': 3,
            'mental_fatigue_now': 5,
            'emotional_drain_after_activities': 7,
            'detachment_from_work_study': 2,
            'unexpected': 1,
          },
        ),
      ),
      throwsA(isA<InvalidEmaResponseException>()),
    );
    expect(await repository.events(type: EventType.emaSubmitted), isEmpty);
  });

  test('instrument and response identifiers stay aligned', () {
    for (final period in EmaPeriod.values) {
      final questions = EmaInstrument.forPeriod(period).questions;
      expect(questions.map((question) => question.id).toSet(), hasLength(5));
    }
  });

  test(
    'historical catch-up is idempotent across concurrent refreshes and restarts',
    () async {
      await buildEngine('2026-12-06T12:00:00+05:30');
      final before = await repository.events(type: EventType.emaMissed);
      final keys = before
          .map((e) => '${e.payload['date']}:${e.payload['period']}')
          .toSet();
      expect(keys.length, before.length);
      expect(
        before.where(
          (e) =>
              e.payload['date'] == '2026-12-03' &&
              e.payload['period'] == 'evening',
        ),
        hasLength(1),
      );
      await Future.wait(List.generate(5, (_) => engine.markMissedEmaWindows()));
      await buildEngine('2026-12-06T12:01:00+05:30');
      expect(await repository.events(type: EventType.emaMissed), before);
    },
  );

  test(
    'existing twelve legacy duplicates do not generate more or suppress another window',
    () async {
      for (var i = 0; i < 12; i++) {
        await repository.append(
          StudyEvent.create(
            id: 'old-missed-$i',
            enrollment: enrollment,
            type: EventType.emaMissed,
            sourceTime: SourceTimestamp.parse('2026-12-06T09:00:00+05:30'),
            appVersion: '1.3.10',
            payload: {
              'date': '2026-12-03',
              'relative_day': -5,
              'period': 'evening',
            },
          ),
        );
      }
      await buildEngine('2026-12-06T12:00:00+05:30');
      final first = await repository.events(type: EventType.emaMissed);
      expect(
        first.where(
          (e) =>
              e.payload['date'] == '2026-12-03' &&
              e.payload['period'] == 'evening',
        ),
        hasLength(12),
      );
      expect(
        first.where(
          (e) =>
              e.payload['date'] == '2026-12-05' &&
              e.payload['period'] == 'evening',
        ),
        hasLength(1),
      );
      expect(first.where((e) => e.id.startsWith('old-missed-')), hasLength(12));
      await engine.markMissedEmaWindows();
      await buildEngine('2026-12-06T12:01:00+05:30');
      expect(await repository.events(type: EventType.emaMissed), first);
    },
  );

  test(
    'whole fifteen-day catch-up records each of the 28 scheduled EMA windows once',
    () async {
      await buildEngine('2026-12-16T12:00:00+05:30');
      final missed = await repository.events(type: EventType.emaMissed);
      expect(missed, hasLength(28));
      expect(
        missed
            .map((e) => '${e.payload['date']}:${e.payload['period']}')
            .toSet(),
        hasLength(28),
      );
      await buildEngine('2026-12-17T12:00:00+05:30');
      expect(await repository.events(type: EventType.emaMissed), missed);
    },
  );

  test('records a closed EMA window as missed exactly once', () async {
    await buildEngine('2026-12-01T11:01:00+05:30');

    await engine.markMissedEmaWindows();
    await engine.markMissedEmaWindows();

    final missed = await repository.events(type: EventType.emaMissed);
    expect(missed, hasLength(1));
    expect(missed.single.payload, containsPair('date', '2026-12-01'));
    expect(missed.single.payload, containsPair('period', 'morning'));
    expect(missed.single.payload, containsPair('ordinal_day', 1));
    expect(missed.single.payload, containsPair('relative_day', -7));
  });

  test(
    'starts lab once and cannot end before supervised assessments',
    () async {
      await buildEngine('2026-12-08T09:00:00+05:30');

      await expectLater(
        engine.endLabSession(),
        throwsA(isA<InvalidLabTransitionException>()),
      );
      await engine.startLabSession();
      await expectLater(
        engine.startLabSession(),
        throwsA(isA<InvalidLabTransitionException>()),
      );
      currentTime = SourceTimestamp.parse('2026-12-08T11:00:00+05:30');
      await expectLater(
        engine.endLabSession(),
        throwsA(isA<InvalidLabTransitionException>()),
      );

      expect(engine.snapshot.labStarted, isTrue);
      expect(engine.snapshot.labEnded, isFalse);
    },
  );

  test('rejects lab markers outside Day zero', () async {
    await buildEngine('2026-12-07T09:00:00+05:30');

    await expectLater(
      engine.startLabSession(),
      throwsA(isA<InvalidLabTransitionException>()),
    );
  });

  test('records a UTC offset change once and preserves both offsets', () async {
    await buildEngine('2026-12-01T08:00:00+05:30');
    currentTime = SourceTimestamp.parse('2026-12-01T08:30:00+04:00');

    await engine.recordClockContextIfChanged();
    await engine.recordClockContextIfChanged();

    final changes = await repository.events(
      type: EventType.clockContextChanged,
    );
    expect(changes, hasLength(1));
    expect(changes.single.payload, <String, Object?>{
      'previous_offset_minutes': 330,
      'new_offset_minutes': 240,
    });
  });

  test('completes after Day plus seven exactly once', () async {
    await buildEngine('2026-12-16T00:01:00+05:30');

    await engine.completeIfDue();
    await engine.completeIfDue();

    expect(engine.snapshot.isComplete, isTrue);
    expect(
      await repository.events(type: EventType.studyCompleted),
      hasLength(1),
    );
  });

  test('reconstructs the same snapshot from persisted events', () async {
    await buildEngine('2026-12-08T09:00:00+05:30');
    await engine.startLabSession();
    final original = engine.snapshot;

    await buildEngine('2026-12-08T09:05:00+05:30');

    expect(engine.snapshot.labStarted, original.labStarted);
    expect(engine.snapshot.labEnded, original.labEnded);
    expect(engine.snapshot.isComplete, original.isComplete);
  });

  test('enforces fixed task order and advances only on completion', () async {
    await buildEngine('2026-12-01T08:00:00+05:30');

    await expectLater(
      engine.startTask(TaskKind.pvt, EmaPeriod.morning),
      throwsA(isA<InvalidTaskOrderException>()),
    );
    await engine.submitEma(
      EmaResponse(
        period: EmaPeriod.morning,
        scores: const <String, int>{
          'mental_fatigue_now': 4,
          'stress_now': 3,
          'emotional_drain_now': 5,
          'sleep_quality_last_night': 7,
          'capability_for_demands_today': 6,
        },
      ),
    );
    expect(engine.batteryProgress(EmaPeriod.morning).nextTask, TaskKind.pvt);

    final attempt = await engine.startTask(TaskKind.pvt, EmaPeriod.morning);
    final started = (await repository.events(
      type: EventType.taskStarted,
    )).single;
    expect(started.payload['instrument_version'], 'pvt-b-v1');
    expect(started.payload['scoring_version'], 'pvt-summary-v1');
    expect(engine.batteryProgress(EmaPeriod.morning).nextTask, TaskKind.pvt);
    await engine.completeTask(
      TaskKind.pvt,
      EmaPeriod.morning,
      attemptId: attempt,
      payload: const <String, Object?>{'valid_trials': 20},
    );
    expect(engine.batteryProgress(EmaPeriod.morning).isComplete, isTrue);
  });

  test('restores an unmatched started task as interrupted', () async {
    await buildEngine('2026-12-01T08:00:00+05:30');
    await engine.submitEma(
      EmaResponse(
        period: EmaPeriod.morning,
        scores: const <String, int>{
          'mental_fatigue_now': 4,
          'stress_now': 3,
          'emotional_drain_now': 5,
          'sleep_quality_last_night': 7,
          'capability_for_demands_today': 6,
        },
      ),
    );
    await engine.startTask(TaskKind.pvt, EmaPeriod.morning);

    await buildEngine('2026-12-01T08:05:00+05:30');

    final pvt = engine
        .batteryProgress(EmaPeriod.morning)
        .tasks
        .singleWhere((task) => task.kind == TaskKind.pvt);
    expect(pvt.state, BatteryTaskState.interrupted);
    expect(await repository.events(type: EventType.taskAborted), hasLength(1));
  });
}
