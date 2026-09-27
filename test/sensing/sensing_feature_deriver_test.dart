import 'package:dwie_cams_app/sensing/sensing_feature_deriver.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Enrollment enrollment;
  var id = 0;

  setUp(() {
    enrollment = Enrollment(
      participantId: 'DWIE-P001',
      labDate: DateTime(2026, 12, 8),
      protocolVersion: '1.0',
      deploymentId: 'deployment-1',
      enrolledAt: DateTime.utc(2026, 12, 1),
    );
    id = 0;
  });

  StudyEvent event(EventType type, String time, Map<String, Object?> payload) =>
      StudyEvent.create(
        id: 'event-${id++}',
        enrollment: enrollment,
        type: type,
        sourceTime: SourceTimestamp.parse(time),
        appVersion: '1.2.0',
        payload: payload,
      );

  test('derives screen sessions, time blocks, and pairing coverage', () {
    final bundle = SensingFeatureDeriver.derive(<StudyEvent>[
      event(EventType.screen, '2026-12-01T00:00:00+05:30', const {
        'state': 'on',
      }),
      event(EventType.screen, '2026-12-01T00:05:00+05:30', const {
        'state': 'off',
      }),
      event(EventType.screen, '2026-12-01T09:00:00+05:30', const {
        'state': 'on',
      }),
      event(EventType.screen, '2026-12-01T09:10:00+05:30', const {
        'state': 'off',
      }),
      event(EventType.screen, '2026-12-01T09:30:00+05:30', const {
        'state': 'unlocked',
      }),
      event(EventType.screen, '2026-12-01T09:30:10+05:30', const {
        'state': 'off',
      }),
      event(EventType.screen, '2026-12-01T10:00:00+05:30', const {
        'state': 'off',
      }),
      event(EventType.screen, '2026-12-01T23:59:00+05:30', const {
        'state': 'on',
      }),
    ]);

    final daily = bundle.daily.single;
    expect(daily['feature_version'], 'sensing-features-v1');
    expect(daily['screen_on_seconds'], 910);
    expect(daily['screen_unlock_count'], 1);
    expect(daily['screen_session_count'], 3);
    expect(daily['screen_session_mean_seconds'], closeTo(303.333, 0.001));
    expect(daily['screen_session_median_seconds'], 300);
    expect(daily['screen_session_max_seconds'], 600);
    expect(daily['screen_short_session_count'], 1);
    expect(daily['screen_morning_seconds'], 610);
    expect(daily['screen_late_night_seconds'], 300);

    final coverage = bundle.coverage.single;
    expect(coverage['screen_unpaired_off_count'], 1);
    expect(coverage['screen_open_session_count'], 1);
    expect(coverage['screen_coverage_state'], 'partial');
  });

  test('deduplicates broad category intervals and reports classification', () {
    final interval = <String, Object?>{
      'category': 'social',
      'duration_seconds': 600,
      'interval_start': '2026-12-01T02:30:00.000Z',
      'interval_end': '2026-12-01T02:45:00.000Z',
      'interval_key': 'a:social',
    };
    final bundle = SensingFeatureDeriver.derive(<StudyEvent>[
      event(EventType.appUsage, '2026-12-01T08:15:00+05:30', interval),
      event(EventType.appUsage, '2026-12-01T08:15:01+05:30', interval),
      event(EventType.appUsage, '2026-12-01T08:30:00+05:30', const {
        'category': 'other',
        'duration_seconds': 300,
        'interval_start': '2026-12-01T02:45:00.000Z',
        'interval_end': '2026-12-01T03:00:00.000Z',
        'interval_key': 'b:other',
      }),
    ]);

    final daily = bundle.daily.single;
    expect(daily['app_usage_total_seconds'], 900);
    expect(daily['app_social_seconds'], 600);
    expect(daily['app_other_seconds'], 300);
    expect(daily['app_social_proportion'], closeTo(2 / 3, 0.0001));
    expect(daily.containsKey('package_name'), isFalse);
    expect(daily['app_session_count'], isNull);
    expect(daily['app_switch_count'], isNull);

    final coverage = bundle.coverage.single;
    expect(coverage['app_interval_count'], 2);
    expect(coverage['app_duplicate_interval_count'], 1);
    expect(coverage['app_classification_coverage'], closeTo(2 / 3, 0.0001));
    expect(coverage['app_switching_supported'], isFalse);
  });

  test(
    'derives step deltas across resets and a labelled screen overlap proxy',
    () {
      final bundle = SensingFeatureDeriver.derive(<StudyEvent>[
        event(EventType.screen, '2026-12-01T10:00:00+05:30', const {
          'state': 'on',
        }),
        event(EventType.steps, '2026-12-01T10:00:00+05:30', const {
          'steps_since_reboot': 100,
        }),
        event(EventType.steps, '2026-12-01T10:30:00+05:30', const {
          'steps_since_reboot': 150,
        }),
        event(EventType.steps, '2026-12-01T11:00:00+05:30', const {
          'steps_since_reboot': 20,
        }),
        event(EventType.screen, '2026-12-01T11:00:00+05:30', const {
          'state': 'off',
        }),
        event(EventType.steps, '2026-12-01T14:30:00+05:30', const {
          'steps_since_reboot': 30,
        }),
      ]);

      final daily = bundle.daily.single;
      expect(daily['step_delta'], 80);
      expect(daily['step_reset_count'], 1);
      expect(daily['screen_walking_proxy_seconds'], 3600);

      final ten = bundle.hourly.singleWhere((row) => row['local_hour'] == 10);
      expect(ten['step_delta'], 50);
      expect(ten['screen_walking_proxy_seconds'], 3600);
      final coverage = bundle.coverage.single;
      expect(coverage['step_sample_count'], 4);
      expect(coverage['step_gap_count'], 1);
      expect(coverage['step_coverage_state'], 'partial');
    },
  );
}
