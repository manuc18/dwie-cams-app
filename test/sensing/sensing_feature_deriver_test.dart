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

  test(
    'native snapshots bound screen time without inventing sessions or bridging gaps',
    () {
      Map<String, Object?> payload(
        String state, {
        bool gap = false,
        String run = 'r',
      }) => {
        'sensing_provenance': 'android_sensing_monitor_v1',
        'monitor_run_id': run,
        'state': state,
        'sample_kind': 'state_snapshot',
        'continuity_gap': gap,
      };
      final result = SensingFeatureDeriver.derive([
        event(
          EventType.screen,
          '2026-12-01T09:00:00+05:30',
          payload('on', gap: true),
        ),
        event(EventType.screen, '2026-12-01T09:05:00+05:30', payload('on')),
        event(EventType.screen, '2026-12-01T10:05:00+05:30', payload('off')),
        event(EventType.screen, '2026-12-01T10:10:00+05:30', payload('off')),
        event(
          EventType.screen,
          '2026-12-01T10:15:00+05:30',
          payload('on', run: 'new'),
        ),
      ]);
      expect(result.daily.single['screen_on_seconds'], 300);
      expect(result.daily.single['screen_unlock_count'], 0);
      expect(result.daily.single['screen_session_count'], 0);
      expect(result.coverage.single['screen_snapshot_count'], 5);
      expect(result.coverage.single['screen_observed_seconds'], 600);
      expect(result.coverage.single['screen_gap_count'], 2);
    },
  );
  test(
    'native steps preserve stationary observations and exclude listener gaps',
    () {
      Map<String, Object?> payload(int steps, int epoch) => {
        'sensing_provenance': 'android_sensing_monitor_v1',
        'monitor_run_id': 'r',
        'step_listener_epoch': epoch,
        'steps_since_reboot': steps,
      };
      final result = SensingFeatureDeriver.derive([
        event(EventType.steps, '2026-12-01T09:00:00+05:30', payload(100, 1)),
        event(EventType.steps, '2026-12-01T09:05:00+05:30', payload(100, 1)),
        event(EventType.steps, '2026-12-01T09:10:00+05:30', payload(120, 1)),
        event(EventType.steps, '2026-12-01T09:15:00+05:30', payload(200, 2)),
        event(EventType.steps, '2026-12-01T10:15:00+05:30', payload(300, 2)),
      ]);
      expect(result.daily.single['step_delta'], 20);
      expect(result.coverage.single['step_gap_count'], 2);
      expect(result.coverage.single['step_unallocated_delta'], 180);
    },
  );

  test('old cached step snapshots explicitly mark coverage partial', () {
    final result = SensingFeatureDeriver.derive([
      event(EventType.steps, '2026-12-01T09:00:00+05:30', {
        'steps_since_reboot': 100,
        'sensing_provenance': 'android_sensing_monitor_v1',
        'monitor_run_id': 'r',
        'step_listener_epoch': 1,
        'counter_event_age_ms': 0,
      }),
      event(EventType.steps, '2026-12-01T09:05:00+05:30', {
        'steps_since_reboot': 100,
        'sensing_provenance': 'android_sensing_monitor_v1',
        'monitor_run_id': 'r',
        'step_listener_epoch': 1,
        'counter_event_age_ms': 900000,
      }),
    ]);
    expect(result.coverage.single['step_stale_snapshot_count'], 1);
    expect(result.coverage.single['step_coverage_state'], 'partial');
  });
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
    expect(daily['feature_version'], 'sensing-features-v2');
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
    expect(
      coverage['screen_coverage_reasons'],
      contains('session_open_at_export'),
    );
  });

  test('deduplicates broad category intervals and reports classification', () {
    final interval = <String, Object?>{
      'category': 'social',
      'duration_seconds': 600,
      'usage_provenance': 'android_usage_events_v2',
      'interval_start': '2026-12-01T02:30:00.000Z',
      'interval_end': '2026-12-01T02:40:00.000Z',
      'interval_key': 'a:social',
    };
    final bundle = SensingFeatureDeriver.derive(<StudyEvent>[
      event(EventType.appUsage, '2026-12-01T08:15:00+05:30', interval),
      event(EventType.appUsage, '2026-12-01T08:15:01+05:30', interval),
      event(EventType.appUsage, '2026-12-01T08:30:00+05:30', const {
        'category': 'other',
        'duration_seconds': 300,
        'usage_provenance': 'android_usage_events_v2',
        'interval_start': '2026-12-01T02:45:00.000Z',
        'interval_end': '2026-12-01T02:50:00.000Z',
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
    'excludes reset and long-gap steps and does not infer walking duration',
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
      expect(daily['step_delta'], 50);
      expect(daily['step_reset_count'], 1);
      expect(daily['screen_walking_proxy_seconds'], isNull);

      final ten = bundle.hourly.singleWhere((row) => row['local_hour'] == 10);
      expect(ten['step_delta'], 50);
      expect(ten['screen_walking_proxy_seconds'], isNull);
      final coverage = bundle.coverage.single;
      expect(coverage['step_sample_count'], 4);
      expect(coverage['step_gap_count'], 1);
      expect(coverage['step_coverage_state'], 'partial');
    },
  );

  Map<String, Object?> usage(
    String start,
    String end,
    String key, {
    String category = 'social',
    int? seconds,
    bool verified = true,
  }) => {
    'category': category,
    'duration_seconds':
        seconds ??
        DateTime.parse(end).difference(DateTime.parse(start)).inSeconds,
    'interval_start': start,
    'interval_end': end,
    'interval_key': key,
    if (verified) 'usage_provenance': 'android_usage_events_v2',
  };

  test('allocates precise app intervals across local midnight and hours', () {
    final bundle = SensingFeatureDeriver.derive([
      event(
        EventType.appUsage,
        '2026-12-02T01:15:00+05:30',
        usage(
          '2026-12-01T23:50:00+05:30',
          '2026-12-02T00:10:00+05:30',
          'midnight',
        ),
      ),
      event(
        EventType.appUsage,
        '2026-12-02T02:00:00+05:30',
        usage('2026-12-02T00:50:00+05:30', '2026-12-02T01:10:00+05:30', 'hour'),
      ),
    ]);
    expect(bundle.daily.first['app_usage_total_seconds'], 600);
    expect(bundle.daily.last['app_usage_total_seconds'], 1800);
    expect(
      bundle.daily.first['study_day'],
      (bundle.daily.last['study_day'] as int) - 1,
    );
    expect(bundle.hourly.map((r) => r['app_usage_total_seconds']), [
      600,
      1200,
      600,
    ]);
  });

  test('excludes unverifiable aggregates and malformed app durations', () {
    final bundle = SensingFeatureDeriver.derive([
      event(
        EventType.appUsage,
        '2026-12-01T09:00:00Z',
        usage(
          '2026-12-01T08:00:00Z',
          '2026-12-01T08:15:00Z',
          'old',
          verified: false,
        ),
      ),
      event(
        EventType.appUsage,
        '2026-12-01T09:00:01Z',
        usage(
          '2026-12-01T08:00:00Z',
          '2026-12-01T08:15:00Z',
          'bad',
          seconds: 9000,
        ),
      ),
      event(
        EventType.appUsage,
        '2026-12-01T09:00:02Z',
        usage('2026-12-01T08:00:00Z', '2026-12-01T08:15:00Z', 'nan', seconds: 0)
          ..['duration_seconds'] = double.nan,
      ),
    ]);
    expect(bundle.daily.single['app_usage_total_seconds'], isNull);
    expect(bundle.coverage.single['app_unverifiable_interval_count'], 1);
    expect(bundle.coverage.single['app_malformed_interval_count'], 2);
    expect(bundle.coverage.single['app_coverage_state'], 'partial');
  });

  test('rejects conflicting overlapping usage regardless of input order', () {
    final first = event(
      EventType.appUsage,
      '2026-12-01T09:00:00Z',
      usage('2026-12-01T08:00:00Z', '2026-12-01T08:15:00Z', 'first'),
    );
    final second = event(
      EventType.appUsage,
      '2026-12-01T09:00:01Z',
      usage(
        '2026-12-01T08:10:00Z',
        '2026-12-01T08:20:00Z',
        'second',
        category: 'video',
      ),
    );
    for (final events in [
      [first, second],
      [second, first],
    ]) {
      final bundle = SensingFeatureDeriver.derive(events);
      expect(bundle.daily.single['app_usage_total_seconds'], isNull);
      expect(bundle.coverage.single['app_overlapping_interval_count'], 2);
    }
  });

  test('does not bridge overnight screen or step observation gaps', () {
    final bundle = SensingFeatureDeriver.derive([
      event(EventType.screen, '2026-12-01T22:00:00Z', {'state': 'on'}),
      event(EventType.steps, '2026-12-01T22:00:00Z', {
        'steps_since_reboot': 100,
      }),
      event(EventType.screen, '2026-12-02T08:00:00Z', {'state': 'off'}),
      event(EventType.steps, '2026-12-02T08:00:00Z', {
        'steps_since_reboot': 500,
      }),
    ]);
    expect(bundle.daily.map((r) => r['screen_on_seconds']), [null, null]);
    expect(bundle.daily.map((r) => r['step_delta']), [null, null]);
    expect(bundle.coverage.last['screen_gap_count'], 1);
    expect(bundle.coverage.last['screen_coverage_state'], 'partial');
    expect(bundle.coverage.last['step_gap_count'], 1);
  });

  test(
    'does not invent hourly or daily timing from cumulative step samples',
    () {
      final bundle = SensingFeatureDeriver.derive([
        event(EventType.steps, '2026-12-01T23:50:00Z', {
          'steps_since_reboot': 100,
        }),
        event(EventType.steps, '2026-12-02T00:10:00Z', {
          'steps_since_reboot': 150,
        }),
        event(EventType.steps, '2026-12-02T00:50:00Z', {
          'steps_since_reboot': 180,
        }),
        event(EventType.steps, '2026-12-02T01:10:00Z', {
          'steps_since_reboot': 200,
        }),
      ]);
      expect(bundle.daily.last['step_delta'], 50);
      expect(bundle.coverage.last['step_unallocated_delta'], 50);
      expect(
        bundle.hourly.fold<int>(
          0,
          (sum, r) => sum + ((r['step_delta'] as int?) ?? 0),
        ),
        30,
      );
    },
  );

  test('paired screen events alone do not establish complete day coverage', () {
    final bundle = SensingFeatureDeriver.derive([
      event(EventType.screen, '2026-12-01T09:00:00Z', {'state': 'on'}),
      event(EventType.screen, '2026-12-01T09:01:00Z', {'state': 'off'}),
    ]);
    expect(bundle.coverage.single['screen_coverage_state'], 'observed');
  });

  test('continuous heartbeats retain long observed screen sessions', () {
    final start = DateTime.utc(2026, 12, 1, 9);
    final observations = <StudyEvent>[
      event(EventType.screen, start.toIso8601String(), {'state': 'on'}),
      for (var minute = 15; minute < 180; minute += 15)
        event(
          EventType.collectionHealth,
          start.add(Duration(minutes: minute)).toIso8601String(),
          {'status': 'heartbeat'},
        ),
      event(
        EventType.screen,
        start.add(const Duration(hours: 3)).toIso8601String(),
        {'state': 'off'},
      ),
    ];
    final bundle = SensingFeatureDeriver.derive(observations);
    expect(bundle.daily.single['screen_on_seconds'], 10800);
    expect(bundle.coverage.single['screen_coverage_state'], 'observed');
  });

  test('fractional app bounds do not discard time after an hour boundary', () {
    final bundle = SensingFeatureDeriver.derive([
      event(
        EventType.appUsage,
        '2026-12-01T10:01:00Z',
        usage(
          '2026-12-01T09:59:59.500Z',
          '2026-12-01T10:00:02.500Z',
          'fractional',
          seconds: 3,
        ),
      ),
    ]);
    expect(bundle.daily.single['app_usage_total_seconds'], 3);
    expect(
      bundle.hourly.fold<num>(
        0,
        (sum, r) => sum + (r['app_usage_total_seconds'] as num),
      ),
      3,
    );
  });
  test('observed empty usage checkpoints distinguish zero from missing', () {
    final bundle = SensingFeatureDeriver.derive([
      event(EventType.collectionHealth, '2026-12-01T10:00:00Z', {
        'status': 'app_usage_checkpoint',
        'usage_provenance': 'android_usage_events_v2',
        'interval_start': '2026-12-01T09:45:00Z',
        'interval_end': '2026-12-01T10:00:00Z',
        'coverage_state': 'observed',
      }),
    ]);
    expect(bundle.daily.single['app_usage_total_seconds'], 0);
    expect(bundle.hourly.single['app_usage_total_seconds'], 0);
    expect(bundle.coverage.single['app_coverage_state'], 'observed');
    expect(bundle.coverage.single['collection_heartbeat_count'], 0);
  });
  test('no paired observation keeps screen and step duration unknown', () {
    final bundle = SensingFeatureDeriver.derive([
      event(EventType.screen, '2026-12-01T09:00:00Z', {'state': 'on'}),
      event(EventType.steps, '2026-12-01T09:00:00Z', {
        'steps_since_reboot': 100,
      }),
    ]);
    expect(bundle.daily.single['screen_on_seconds'], isNull);
    expect(bundle.daily.single['step_delta'], isNull);
  });

  test('unavailable checkpoint does not turn absent usage into zero', () {
    final bundle = SensingFeatureDeriver.derive([
      event(EventType.collectionHealth, '2026-12-01T10:00:00Z', {
        'status': 'app_usage_checkpoint',
        'usage_provenance': 'android_usage_events_v2',
        'interval_start': '2026-12-01T09:45:00Z',
        'interval_end': '2026-12-01T10:00:00Z',
        'coverage_state': 'unavailable',
      }),
    ]);
    expect(bundle.daily.single['app_usage_total_seconds'], isNull);
    expect(bundle.hourly.single['app_usage_total_seconds'], isNull);
    expect(bundle.coverage.single['app_coverage_state'], 'partial');
  });

  test('a checkpoint cannot conceal rejected app segments as known zero', () {
    final bundle = SensingFeatureDeriver.derive([
      event(EventType.collectionHealth, '2026-12-01T10:00:00Z', {
        'status': 'app_usage_checkpoint',
        'usage_provenance': 'android_usage_events_v2',
        'interval_start': '2026-12-01T09:45:00Z',
        'interval_end': '2026-12-01T10:00:00Z',
        'coverage_state': 'observed',
      }),
      event(
        EventType.appUsage,
        '2026-12-01T10:00:01Z',
        usage(
          '2026-12-01T09:45:00Z',
          '2026-12-01T10:00:00Z',
          'bad',
          seconds: 9999,
        ),
      ),
    ]);
    expect(bundle.daily.single['app_usage_total_seconds'], isNull);
    expect(bundle.coverage.single['app_coverage_state'], 'partial');
  });
  test('exclusive midnight app endpoints do not create following-day rows', () {
    final bundle = SensingFeatureDeriver.derive([
      event(
        EventType.appUsage,
        '2026-12-02T00:00:00+05:30',
        usage(
          '2026-12-01T23:45:00+05:30',
          '2026-12-02T00:00:00+05:30',
          'midnight-end',
        ),
      ),
      event(EventType.collectionHealth, '2026-12-02T00:00:00+05:30', {
        'status': 'app_usage_checkpoint',
        'usage_provenance': 'android_usage_events_v2',
        'interval_start': '2026-12-01T23:45:00+05:30',
        'interval_end': '2026-12-02T00:00:00+05:30',
        'coverage_state': 'observed',
      }),
    ]);
    expect(bundle.daily, hasLength(1));
    expect(bundle.coverage, hasLength(1));
    expect(bundle.daily.single['local_date'], '2026-12-01');
    expect(bundle.daily.single['app_usage_total_seconds'], 900);
    expect(bundle.hourly.single['local_hour'], 23);
  });
  test('retains subsecond foreground segments without false zero usage', () {
    final first = usage(
      '2026-12-01T09:00:00.000Z',
      '2026-12-01T09:00:00.600Z',
      'first-short',
      seconds: 1,
    )..['duration_seconds'] = 0.6;
    final second = usage(
      '2026-12-01T09:00:01.000Z',
      '2026-12-01T09:00:01.600Z',
      'second-short',
      seconds: 1,
    )..['duration_seconds'] = 0.6;
    final bundle = SensingFeatureDeriver.derive([
      event(EventType.appUsage, '2026-12-01T09:01:00Z', first),
      event(EventType.appUsage, '2026-12-01T09:01:00Z', second),
    ]);
    expect(bundle.daily.single['app_usage_total_seconds'], closeTo(1.2, 1e-9));
    expect(bundle.hourly.single['app_social_seconds'], closeTo(1.2, 1e-9));
    expect(
      bundle.coverage.single['app_classified_seconds'],
      closeTo(1.2, 1e-9),
    );
    expect(bundle.coverage.single['app_malformed_interval_count'], 0);
  });

  test('allocates milliseconds across an hour boundary exactly', () {
    final interval = usage(
      '2026-12-01T09:59:59.700Z',
      '2026-12-01T10:00:00.400Z',
      'short-boundary',
      seconds: 1,
    )..['duration_seconds'] = 0.7;
    final bundle = SensingFeatureDeriver.derive([
      event(EventType.appUsage, '2026-12-01T10:01:00Z', interval),
    ]);
    expect(bundle.daily.single['app_usage_total_seconds'], closeTo(0.7, 1e-9));
    expect(bundle.hourly.first['app_usage_total_seconds'], closeTo(0.3, 1e-9));
    expect(bundle.hourly.last['app_usage_total_seconds'], closeTo(0.4, 1e-9));
  });
}
