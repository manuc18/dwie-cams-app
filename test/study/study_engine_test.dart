import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_engine.dart';
import 'package:dwie_cams_app/study/study_models.dart';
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
    const response = EmaResponse(
      period: EmaPeriod.morning,
      fatigue: 4,
      stress: 3,
      workload: 5,
      sleepQuality: 7,
    );

    await engine.submitEma(response);

    expect(engine.snapshot.completedEmaPeriods, <EmaPeriod>{EmaPeriod.morning});
    await expectLater(
      engine.submitEma(response),
      throwsA(isA<ImmutableSubmissionException>()),
    );
    expect(await repository.events(type: EventType.emaSubmitted), hasLength(1));
  });

  test('rejects EMA after the window and values outside zero to ten', () async {
    await buildEngine('2026-12-01T11:01:00+05:30');

    await expectLater(
      engine.submitEma(
        const EmaResponse(
          period: EmaPeriod.morning,
          fatigue: 4,
          stress: 3,
          workload: 5,
          sleepQuality: 7,
        ),
      ),
      throwsA(isA<EmaWindowClosedException>()),
    );

    currentTime = SourceTimestamp.parse('2026-12-01T18:30:00+05:30');
    await expectLater(
      engine.submitEma(
        const EmaResponse(
          period: EmaPeriod.evening,
          fatigue: 11,
          stress: 3,
          workload: 5,
          sleepNotApplicable: true,
        ),
      ),
      throwsA(isA<InvalidEmaResponseException>()),
    );
  });

  test('requires an evening sleep answer or explicit not applicable', () async {
    await buildEngine('2026-12-01T19:00:00+05:30');

    await expectLater(
      engine.submitEma(
        const EmaResponse(
          period: EmaPeriod.evening,
          fatigue: 4,
          stress: 3,
          workload: 5,
        ),
      ),
      throwsA(isA<InvalidEmaResponseException>()),
    );

    await engine.submitEma(
      const EmaResponse(
        period: EmaPeriod.evening,
        fatigue: 4,
        stress: 3,
        workload: 5,
        sleepNotApplicable: true,
      ),
    );
    expect(await repository.events(type: EventType.emaSubmitted), hasLength(1));
  });

  test('records a closed EMA window as missed exactly once', () async {
    await buildEngine('2026-12-01T11:01:00+05:30');

    await engine.markMissedEmaWindows();
    await engine.markMissedEmaWindows();

    final missed = await repository.events(type: EventType.emaMissed);
    expect(missed, hasLength(1));
    expect(missed.single.payload, <String, Object?>{
      'date': '2026-12-01',
      'period': 'morning',
    });
  });

  test('enforces ordered single-use lab markers on Day zero', () async {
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
    await engine.endLabSession();

    expect(engine.snapshot.labStarted, isTrue);
    expect(engine.snapshot.labEnded, isTrue);
  });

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
}
