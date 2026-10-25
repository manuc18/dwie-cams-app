import 'package:dwie_cams_app/study/ema_window_identity.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final enrollment = Enrollment(
    participantId: 'DWIE-P999',
    labDate: DateTime(2026, 12, 8),
    protocolVersion: '1.4',
    deploymentId: 'identity-test',
    enrolledAt: DateTime.utc(2026, 12, 1),
  );
  StudyEvent event(
    Map<String, Object?> payload, {
    EventType type = EventType.emaMissed,
  }) => StudyEvent.create(
    id: 'test',
    enrollment: enrollment,
    type: type,
    sourceTime: SourceTimestamp.parse('2026-12-06T12:00:00+05:30'),
    appVersion: 'test',
    payload: payload,
  );
  test(
    'intended date takes precedence over logging day and conflicting relative metadata',
    () {
      final raw = event({
        'date': '2026-12-03',
        'relative_day': -2,
        'period': 'evening',
      });
      expect(raw.studyDay, -2);
      final id = EmaWindowIdentity.fromEvent(raw, enrollment.labDate)!;
      expect(id.date, '2026-12-03');
      expect(id.relativeDay, -5);
    },
  );
  test('legacy missed log without date uses intended relative day', () {
    final id = EmaWindowIdentity.fromEvent(
      event({'relative_day': -5, 'period': 'evening'}),
      enrollment.labDate,
    )!;
    expect(id.date, '2026-12-03');
    expect(id.relativeDay, -5);
  });
  test(
    'legacy same-day log without intended metadata retains recorded day',
    () {
      expect(
        EmaWindowIdentity.fromEvent(
          event({'period': 'morning'}),
          enrollment.labDate,
        )!.relativeDay,
        -2,
      );
    },
  );
  test(
    'invalid rolled-over dates are not accepted as intended calendar days',
    () {
      final id = EmaWindowIdentity.fromEvent(
        event({'date': '2026-02-30', 'relative_day': -5, 'period': 'evening'}),
        enrollment.labDate,
      )!;
      expect(id.date, '2026-12-03');
    },
  );
  test('only actual EMA records with a valid period contribute to windows', () {
    expect(
      EmaWindowIdentity.fromEvent(
        event({'period': 'evening'}, type: EventType.screen),
        enrollment.labDate,
      ),
      isNull,
    );
    expect(
      EmaWindowIdentity.fromEvent(
        event({'period': 'invalid'}),
        enrollment.labDate,
      ),
      isNull,
    );
  });
}
