import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/study/study_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Enrollment enrollment;
  late StudySchedule schedule;

  setUp(() {
    enrollment = Enrollment(
      participantId: 'DWIE-P001',
      labDate: DateTime(2026, 12, 8),
      protocolVersion: '1.0',
      deploymentId: 'deployment-1',
      enrolledAt: DateTime.utc(2026, 12, 1, 9),
    );
    schedule = StudySchedule(enrollment, const StudyProtocolConfig.phase1());
  });

  test('rejects identifiers that cannot act as pseudonymous analysis keys', () {
    expect(Enrollment.isValidParticipantId('DWIE-P001'), isTrue);
    expect(Enrollment.isValidParticipantId('P001'), isFalse);
    expect(Enrollment.isValidParticipantId('DWIE-P01'), isFalse);
    expect(Enrollment.isValidParticipantId('DWIE-P001 '), isFalse);
  });

  test('derives the complete seven-plus-one-plus-seven day window', () {
    expect(schedule.startDate, DateTime(2026, 12, 1));
    expect(schedule.endDate, DateTime(2026, 12, 15));
    expect(schedule.relativeDayAt(DateTime(2026, 12, 1, 23, 59)), -7);
    expect(schedule.relativeDayAt(DateTime(2026, 12, 8, 12)), 0);
    expect(schedule.relativeDayAt(DateTime(2026, 12, 15, 23, 59)), 7);
    expect(schedule.ordinalDayAt(DateTime(2026, 12, 1, 23, 59)), 1);
    expect(schedule.ordinalDayAt(DateTime(2026, 12, 8, 12)), 8);
    expect(schedule.ordinalDayAt(DateTime(2026, 12, 15, 23, 59)), 15);
  });

  test('reports the participant phase at every study boundary', () {
    expect(
      schedule.phaseAt(DateTime(2026, 11, 30, 23, 59)),
      StudyPhase.preStudy,
    );
    expect(schedule.phaseAt(DateTime(2026, 12, 1)), StudyPhase.baseline);
    expect(schedule.phaseAt(DateTime(2026, 12, 8, 12)), StudyPhase.lab);
    expect(schedule.phaseAt(DateTime(2026, 12, 9)), StudyPhase.followUp);
    expect(schedule.phaseAt(DateTime(2026, 12, 16)), StudyPhase.complete);
  });

  test('builds configured local EMA windows without changing the date', () {
    expect(
      schedule.emaWindow(DateTime(2026, 12, 3, 23), EmaPeriod.morning),
      EmaWindow(
        opensAt: DateTime(2026, 12, 3, 7),
        closesAt: DateTime(2026, 12, 3, 11),
      ),
    );
    expect(
      schedule.emaWindow(DateTime(2026, 12, 3, 1), EmaPeriod.evening),
      EmaWindow(
        opensAt: DateTime(2026, 12, 3, 18),
        closesAt: DateTime(2026, 12, 3, 22),
      ),
    );
  });

  test('preserves source offsets while canonical timestamps remain UTC', () {
    final beforeChange = SourceTimestamp.parse('2026-12-03T08:00:00+05:30');
    final afterChange = SourceTimestamp.parse('2026-12-03T08:00:00+04:00');

    expect(beforeChange.sourceOffsetMinutes, 330);
    expect(afterChange.sourceOffsetMinutes, 240);
    expect(beforeChange.utcTimestamp, DateTime.utc(2026, 12, 3, 2, 30));
    expect(afterChange.utcTimestamp, DateTime.utc(2026, 12, 3, 4));
  });
}
