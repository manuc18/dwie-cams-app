import 'package:dwie_cams_app/notifications/ema_notification_service.dart';
import 'package:dwie_cams_app/study/study_engine.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/study/study_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Enrollment enrollment;
  late StudySchedule schedule;
  late FakeNotificationBackend backend;
  late EmaNotificationService service;

  setUp(() {
    enrollment = Enrollment(
      participantId: 'DWIE-P001',
      labDate: DateTime(2026, 12, 8),
      protocolVersion: '1.0',
      deploymentId: 'deployment-1',
      enrolledAt: DateTime.utc(2026, 12, 1),
    );
    schedule = StudySchedule(enrollment, const StudyProtocolConfig.phase1());
    backend = FakeNotificationBackend();
    service = EmaNotificationService(backend: backend);
  });

  test('schedules only future reminders with stable unique IDs', () async {
    await service.synchronize(
      schedule: schedule,
      snapshot: const StudySnapshot(
        completedEmaPeriods: <EmaPeriod>{},
        labStarted: false,
        labEnded: false,
        isComplete: false,
      ),
      now: SourceTimestamp.parse('2026-12-01T09:00:00+05:30'),
    );

    expect(backend.scheduled.where((item) => item.when.day == 1), hasLength(3));
    expect(
      backend.scheduled.any(
        (item) => item.when.day == 1 && item.when.hour == 7,
      ),
      isFalse,
    );
    expect(
      backend.scheduled.map((item) => item.id).toSet(),
      hasLength(backend.scheduled.length),
    );
    expect(backend.scheduled.length, lessThanOrEqualTo(15 * 4));
    expect(
      backend.scheduled.any((item) => item.title == 'Morning tasks'),
      isTrue,
    );
    expect(
      backend.scheduled.any(
        (item) => item.when.day == 8 && item.period == EmaPeriod.morning,
      ),
      isFalse,
    );
    expect(
      backend.scheduled.firstWhere((item) => item.when.day == 8).body,
      contains('CBI-S'),
    );
  });

  test('cancels a submitted period and all reminders on completion', () async {
    const morningComplete = StudySnapshot(
      completedEmaPeriods: <EmaPeriod>{EmaPeriod.morning},
      labStarted: false,
      labEnded: false,
      isComplete: false,
    );
    await service.synchronize(
      schedule: schedule,
      snapshot: morningComplete,
      now: SourceTimestamp.parse('2026-12-01T09:00:00+05:30'),
      completedBatteryIds: const <String>{'day-1-morning'},
    );
    expect(
      backend.scheduled.where(
        (item) => item.when.day == 1 && item.period == EmaPeriod.morning,
      ),
      isEmpty,
    );

    await service.synchronize(
      schedule: schedule,
      snapshot: const StudySnapshot(
        completedEmaPeriods: <EmaPeriod>{},
        labStarted: false,
        labEnded: false,
        isComplete: true,
      ),
      now: SourceTimestamp.parse('2026-12-16T09:00:00+05:30'),
    );
    expect(backend.scheduled, isEmpty);
  });
}
