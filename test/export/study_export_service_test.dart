import 'dart:io';
import 'dart:convert';

import 'package:dwie_cams_app/export/study_export_service.dart';
import 'package:dwie_cams_app/sensing/app_usage_collector.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/lab_assessment.dart';
import 'package:dwie_cams_app/study/pss10_instrument.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/study/vas_f_instrument.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;
  late RepositorySnapshot snapshot;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('dwie-export-test-');
    final enrollment = Enrollment(
      participantId: 'DWIE-P001',
      labDate: DateTime(2026, 12, 8),
      protocolVersion: '1.0',
      deploymentId: 'deployment-1',
      enrolledAt: DateTime.utc(2026, 12, 1, 3, 30),
    );
    snapshot = RepositorySnapshot(
      enrollment: enrollment,
      protocol: const StudyProtocolConfig.phase1(),
      events: <StudyEvent>[
        StudyEvent(
          id: 'ema-legacy',
          participantId: enrollment.participantId,
          deploymentId: enrollment.deploymentId,
          studyDay: -7,
          phase: StudyPhase.baseline,
          type: EventType.emaSubmitted,
          sourceTime: SourceTimestamp.parse('2026-12-01T08:00:00+05:30'),
          protocolVersion: '1.0',
          appVersion: '1.0.0',
          schemaVersion: 1,
          payload: const <String, Object?>{
            'period': 'morning',
            'fatigue': 4,
            'stress': 3,
            'workload': 5,
            'sleep_quality': 7,
            'sleep_not_applicable': false,
          },
        ),
        StudyEvent.create(
          id: 'ema-v2',
          enrollment: enrollment,
          type: EventType.emaSubmitted,
          sourceTime: SourceTimestamp.parse('2026-12-01T19:00:00+05:30'),
          appVersion: '1.1.0',
          schemaVersion: 2,
          payload: EmaResponse(
            period: EmaPeriod.morning,
            scores: const <String, int>{
              'mental_fatigue_now': 2,
              'stress_now': 3,
              'emotional_drain_now': 4,
              'sleep_quality_last_night': 8,
              'capability_for_demands_today': 9,
            },
          ).toJson(),
        ),
        StudyEvent.create(
          id: 'permission-1',
          enrollment: enrollment,
          type: EventType.permissionChanged,
          sourceTime: SourceTimestamp.parse('2026-12-01T09:01:00+05:30'),
          appVersion: '1.0.0',
          payload: const <String, Object?>{
            'permission': 'physicalActivity',
            'state': 'allowed',
          },
        ),
        StudyEvent.create(
          id: 'battery-1',
          enrollment: enrollment,
          type: EventType.battery,
          sourceTime: SourceTimestamp.parse('2026-12-01T09:02:00+05:30'),
          appVersion: '1.1.0',
          schemaVersion: 3,
          payload: const <String, Object?>{
            'level_percent': 82,
            'charging_state': 'charging',
          },
        ),
        StudyEvent.create(
          id: 'screen-on-1',
          enrollment: enrollment,
          type: EventType.screen,
          sourceTime: SourceTimestamp.parse('2026-12-01T09:10:00+05:30'),
          appVersion: '1.2.0',
          payload: const <String, Object?>{'state': 'on'},
        ),
        StudyEvent.create(
          id: 'screen-off-1',
          enrollment: enrollment,
          type: EventType.screen,
          sourceTime: SourceTimestamp.parse('2026-12-01T09:15:00+05:30'),
          appVersion: '1.2.0',
          payload: const <String, Object?>{'state': 'off'},
        ),
        StudyEvent.create(
          id: 'steps-1',
          enrollment: enrollment,
          type: EventType.steps,
          sourceTime: SourceTimestamp.parse('2026-12-01T09:10:00+05:30'),
          appVersion: '1.2.0',
          payload: const <String, Object?>{'steps_since_reboot': 100},
        ),
        StudyEvent.create(
          id: 'steps-2',
          enrollment: enrollment,
          type: EventType.steps,
          sourceTime: SourceTimestamp.parse('2026-12-01T09:15:00+05:30'),
          appVersion: '1.2.0',
          payload: const <String, Object?>{'steps_since_reboot': 120},
        ),
        StudyEvent.create(
          id: 'usage-1',
          enrollment: enrollment,
          type: EventType.appUsage,
          sourceTime: SourceTimestamp.parse('2026-12-01T09:15:00+05:30'),
          appVersion: '1.2.0',
          payload: const <String, Object?>{
            'category': 'productivity',
            'duration_seconds': 240,
            'interval_start': '2026-12-01T03:30:00.000Z',
            'interval_end': '2026-12-01T03:45:00.000Z',
            'interval_key': 'fixture:productivity',
          },
        ),
        StudyEvent.create(
          id: 'lab-start-1',
          enrollment: enrollment,
          type: EventType.labStarted,
          sourceTime: SourceTimestamp.parse('2026-12-08T09:00:00+05:30'),
          appVersion: '1.3.0',
          labSessionId: 'lab-session-1',
          payload: const <String, Object?>{},
        ),
        StudyEvent.create(
          id: 'pss-1',
          enrollment: enrollment,
          type: EventType.pss10Submitted,
          sourceTime: SourceTimestamp.parse('2026-12-08T09:02:00+05:30'),
          appVersion: '1.3.0',
          labSessionId: 'lab-session-1',
          payload: Pss10Response(<int, int>{
            for (var item = 1; item <= 10; item++) item: 2,
          }).toJson(),
        ),
        StudyEvent.create(
          id: 'vas-pre-1',
          enrollment: enrollment,
          type: EventType.vasFSubmitted,
          sourceTime: SourceTimestamp.parse('2026-12-08T09:06:00+05:30'),
          appVersion: '1.3.0',
          labSessionId: 'lab-session-1',
          payload: VasFResponse(
            phase: LabAssessmentPhase.preExperiment,
            responses: <int, int>{
              for (var item = 1; item <= 18; item++) item: 40,
            },
          ).toJson(),
        ),
        StudyEvent.create(
          id: 'lab-experiment-start-1',
          enrollment: enrollment,
          type: EventType.labExperimentStarted,
          sourceTime: SourceTimestamp.parse('2026-12-08T09:06:00+05:30'),
          appVersion: '1.3.0',
          labSessionId: 'lab-session-1',
          payload: const <String, Object?>{},
        ),
        StudyEvent.create(
          id: 'lab-experiment-end-1',
          enrollment: enrollment,
          type: EventType.labExperimentEnded,
          sourceTime: SourceTimestamp.parse('2026-12-08T10:00:00+05:30'),
          appVersion: '1.3.0',
          labSessionId: 'lab-session-1',
          payload: const <String, Object?>{},
        ),
        StudyEvent.create(
          id: 'vas-post-1',
          enrollment: enrollment,
          type: EventType.vasFSubmitted,
          sourceTime: SourceTimestamp.parse('2026-12-08T10:04:00+05:30'),
          appVersion: '1.3.0',
          labSessionId: 'lab-session-1',
          payload: VasFResponse(
            phase: LabAssessmentPhase.postExperiment,
            responses: <int, int>{
              for (var item = 1; item <= 18; item++) item: 60,
            },
          ).toJson(),
        ),
        StudyEvent.create(
          id: 'lab-end-1',
          enrollment: enrollment,
          type: EventType.labEnded,
          sourceTime: SourceTimestamp.parse('2026-12-08T10:05:00+05:30'),
          appVersion: '1.3.0',
          labSessionId: 'lab-session-1',
          payload: const <String, Object?>{},
        ),
        StudyEvent.create(
          id: 'pvt-start-1',
          enrollment: enrollment,
          type: EventType.taskStarted,
          sourceTime: SourceTimestamp.parse('2026-12-01T09:04:00+05:30'),
          appVersion: '1.2.0',
          payload: const <String, Object?>{
            'plan_id': 'day-1-morning',
            'task_kind': 'pvt',
            'attempt_id': 'pvt-attempt-1',
            'ordinal_day': 1,
            'relative_day': -7,
            'period': 'morning',
            'instrument_version': 'pvt-b-v1',
            'scoring_version': 'pvt-summary-v1',
          },
        ),
        StudyEvent.create(
          id: 'pvt-complete-1',
          enrollment: enrollment,
          type: EventType.pvtCompleted,
          sourceTime: SourceTimestamp.parse('2026-12-01T09:08:00+05:30'),
          appVersion: '1.2.0',
          payload: const <String, Object?>{
            'plan_id': 'day-1-morning',
            'task_kind': 'pvt',
            'attempt_id': 'pvt-attempt-1',
            'ordinal_day': 1,
            'relative_day': -7,
            'period': 'morning',
            'instrument_version': 'pvt-b-v1',
            'summary_version': 'pvt-summary-v1',
            'lapse_threshold_ms': 355,
            'presentation': <String, Object?>{
              'version': 'dwie-pvtb-mobile-v2',
              'stimulus_panel_width_dp': 240,
            },
            'trials': <Object?>[
              <String, Object?>{
                'delay_ms': 1200,
                'target_onset_monotonic_ms': 4200,
                'response_ms': 300,
                'classification': 'valid',
                'source_timestamp': '2026-12-01T09:05:00+05:30',
                'utc_timestamp': '2026-12-01T03:35:00.000Z',
                'source_offset_minutes': 330,
              },
            ],
            'summary': <String, Object?>{
              'trial_count': 1,
              'valid_response_count': 1,
              'mean_response_ms': 300,
              'median_response_ms': 300,
              'standard_deviation_ms': 0,
              'reciprocal_speed': 3.333333,
              'fastest_10_percent_mean_ms': 300,
              'slowest_10_percent_mean_ms': 300,
              'lapse_count': 0,
              'lapse_rate': 0,
              'false_start_count': 0,
              'omission_count': 0,
            },
          },
        ),
        StudyEvent.create(
          id: 'flanker-complete-1',
          enrollment: enrollment,
          type: EventType.flankerCompleted,
          sourceTime: SourceTimestamp.parse('2026-12-02T19:08:00+05:30'),
          appVersion: '1.2.0',
          payload: const <String, Object?>{
            'plan_id': 'day-2-evening',
            'task_kind': 'flanker',
            'attempt_id': 'flanker-attempt-1',
            'ordinal_day': 2,
            'relative_day': -6,
            'period': 'evening',
            'instrument_version': 'flanker-v1',
            'summary_version': 'flanker-summary-v1',
            'generator_version': 'flanker-sequence-v1',
            'seed': 42,
            'trials': <Object?>[
              <String, Object?>{
                'condition': 'incongruent',
                'direction': 'left',
                'flanker_direction': 'right',
                'stimulus_onset_monotonic_ms': 500,
                'response_ms': 450,
                'correct': true,
                'omitted': false,
                'source_timestamp': '2026-12-02T19:05:00+05:30',
                'utc_timestamp': '2026-12-02T13:35:00.000Z',
                'source_offset_minutes': 330,
              },
            ],
            'summary': <String, Object?>{
              'overall_accuracy': 1,
              'congruent_accuracy': 0,
              'incongruent_accuracy': 1,
              'congruent_median_ms': 0,
              'incongruent_median_ms': 450,
              'rt_interference_ms': 450,
              'accuracy_interference': -1,
              'omission_count': 0,
              'excluded_trial_count': 0,
            },
          },
        ),
      ],
    );
  });

  tearDown(() => directory.delete(recursive: true));

  test(
    'EMA window export counts historical duplicates once and keeps raw evidence',
    () async {
      final enrollment = snapshot.enrollment!;
      final events = <StudyEvent>[
        for (var i = 0; i < 12; i++)
          StudyEvent.create(
            id: 'legacy-missed-$i',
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
        StudyEvent.create(
          id: 'submitted-next-day',
          enrollment: enrollment,
          type: EventType.emaSubmitted,
          sourceTime: SourceTimestamp.parse('2026-12-04T08:00:00+05:30'),
          appVersion: '1.3.11',
          payload: {
            'date': '2026-12-04',
            'period': 'morning',
            'responses': <String, int>{},
          },
        ),
        StudyEvent.create(
          id: 'erroneous-missed-same-submitted-window',
          enrollment: enrollment,
          type: EventType.emaMissed,
          sourceTime: SourceTimestamp.parse('2026-12-06T09:00:00+05:30'),
          appVersion: '1.3.10',
          payload: {
            'date': '2026-12-04',
            'relative_day': -4,
            'period': 'morning',
          },
        ),
      ];
      final data = RepositorySnapshot(
        enrollment: enrollment,
        protocol: snapshot.protocol,
        events: events,
      );
      final service = StudyExportService(exportDirectory: directory);
      final path = await service.createExport(data, password: 'test-password');
      final verified = await service.verifyExport(
        path,
        password: 'test-password',
      );
      final csv = utf8.decode(verified.files['tables/ema_windows.csv']!);
      final lines = const LineSplitter().convert(csv);
      expect(lines, hasLength(3));
      expect(
        lines[1],
        contains('"2026-12-03","-5","3","evening","missed","1","0","12","11"'),
      );
      expect(
        lines[2],
        contains('"2026-12-04","-4","4","morning","submitted","0","1","1","0"'),
      );
      final raw = const LineSplitter().convert(
        utf8.decode(verified.files['events/ema.ndjson']!),
      );
      expect(raw, hasLength(14));
      expect(verified.manifest['record_count'], 14);
      expect(events.where((e) => e.type == EventType.emaMissed), hasLength(13));
    },
  );

  test(
    'precise subsecond usage survives encrypted export with versioned coverage',
    () async {
      final repository = MemoryStudyRepository();
      final enrollment = snapshot.enrollment!;
      await repository.saveEnrollment(enrollment, snapshot.protocol!);
      final start = enrollment.enrolledAt;
      await AppUsageCollector(
        repository: repository,
        enrollment: enrollment,
        appVersion: '1.3.7',
        start: start,
        end: start.add(const Duration(days: 1)),
        now: () => start.add(const Duration(minutes: 1)),
        reader: ({required start, required end, required consentStart}) async =>
            {
              'segments': [
                {
                  'start_ms': start.millisecondsSinceEpoch,
                  'end_ms': start.millisecondsSinceEpoch + 600,
                  'category': 'social',
                },
                {
                  'start_ms': start.millisecondsSinceEpoch + 600,
                  'end_ms': start.millisecondsSinceEpoch + 1200,
                  'category': 'other',
                },
              ],
              'unknown_ms': 0,
              'coverage_state': 'observed',
            },
      ).collect();
      final service = StudyExportService(exportDirectory: directory);
      final path = await service.createExport(
        await repository.snapshot(),
        password: 'synthetic test password',
      );
      final verified = await service.verifyExport(
        path,
        password: 'synthetic test password',
      );
      final raw = utf8.decode(verified.files['events/sensing.ndjson']!);
      expect(raw, contains('android_usage_events_v2'));
      expect(raw, contains('0.6'));
      final csv = utf8.decode(verified.files['tables/sensing_daily.csv']!);
      final rows = csv
          .trim()
          .split('\n')
          .map(
            (line) =>
                line.trim().substring(1, line.trim().length - 1).split('","'),
          )
          .toList();
      expect(rows[1][rows.first.indexOf('app_usage_total_seconds')], '1.2');
      expect(
        rows[1][rows.first.indexOf('feature_version')],
        'sensing-features-v2',
      );
      expect(
        utf8.decode(verified.files['tables/sensing_coverage.csv']!),
        contains('observed'),
      );
      expect(raw, isNot(contains('packageName')));
    },
  );

  test('creates and verifies a complete password-encrypted export', () async {
    final service = StudyExportService(
      exportDirectory: directory,
      randomBytes: (int count) => List<int>.generate(count, (int i) => i + 1),
    );

    final path = await service.createExport(
      snapshot,
      password: 'correct horse battery staple',
    );
    final bytes = await File(path).readAsBytes();
    final verified = await service.verifyExport(
      path,
      password: 'correct horse battery staple',
    );

    expect(String.fromCharCodes(bytes.take(5)), 'DWIE1');
    expect(verified.header['version'], 1);
    expect(verified.manifest['participant_id'], 'DWIE-P001');
    expect(verified.manifest['deployment_id'], 'deployment-1');
    expect(verified.manifest['protocol_version'], '1.0');
    expect(verified.manifest['schema_version'], 4);
    expect(verified.manifest['schema_versions'], <Object?>[1, 2, 3, 4]);
    expect(
      verified.files.keys,
      containsAll(<String>[
        'events/ema.ndjson',
        'events/coverage.ndjson',
        'tables/ema.csv',
        'tables/lab_markers.csv',
        'tables/lab_timeline.csv',
        'tables/pss10_responses.csv',
        'tables/pss10_scores.csv',
        'tables/vas_f_responses.csv',
        'tables/vas_f_scores.csv',
        'tables/pvt_sessions.csv',
        'tables/pvt_trials.csv',
        'tables/flanker_sessions.csv',
        'tables/flanker_trials.csv',
        'tables/cbi_s_responses.csv',
        'tables/cbi_s_scores.csv',
        'tables/task_attempts.csv',
        'tables/coverage.csv',
        'tables/permissions.csv',
        'tables/sensing.csv',
        'tables/sensing_daily.csv',
        'tables/sensing_hourly.csv',
        'tables/sensing_coverage.csv',
        'data_dictionary.csv',
        'manifest.json',
      ]),
    );
    expect(File(path).uri.pathSegments.last, startsWith('DWIE_P001_'));
    expect(File(path).uri.pathSegments.last, isNot(contains('DWIE_DWIE')));

    final emaCsv = utf8.decode(verified.files['tables/ema.csv']!);
    expect(
      emaCsv,
      startsWith(
        '"event_id","participant_id","deployment_id","battery_id","task_kind","attempt_id","ordinal_day","relative_day","period","source_timestamp","utc_timestamp","source_offset_minutes","schema_version","instrument_version","scoring_version","question_id","question_text","score","response_anchor","scale_min","scale_max"',
      ),
    );
    expect(emaCsv, contains('"ema-legacy","DWIE-P001","deployment-1"'));
    expect(emaCsv, contains('"ema-v2","DWIE-P001","deployment-1"'));
    final pvtSessions = utf8.decode(verified.files['tables/pvt_sessions.csv']!);
    expect(
      pvtSessions,
      contains('"lapse_threshold_ms","presentation","trial_count"'),
    );
    expect(pvtSessions, contains('dwie-pvtb-mobile-v2'));
    expect(pvtSessions, contains('stimulus_panel_width_dp'));
    expect(pvtSessions, contains('"pvt-complete-1"'));
    final pvtTrials = utf8.decode(verified.files['tables/pvt_trials.csv']!);
    expect(
      pvtTrials,
      contains(
        '"planned_delay_ms","target_onset_monotonic_ms","response_ms","classification"',
      ),
    );
    expect(pvtTrials, contains('"1200","4200","300","valid"'));
    final flankerTrials = utf8.decode(
      verified.files['tables/flanker_trials.csv']!,
    );
    expect(
      flankerTrials,
      contains('"condition","target_direction","flanker_direction"'),
    );
    expect(flankerTrials, contains('"incongruent","left","right"'));
    final sensingCsv = utf8.decode(verified.files['tables/sensing.csv']!);
    expect(sensingCsv, contains('"battery-1"'));
    expect(sensingCsv, contains('"level_percent","82","percent"'));
    final sensingDaily = utf8.decode(
      verified.files['tables/sensing_daily.csv']!,
    );
    expect(sensingDaily, contains('"feature_version"'));
    expect(sensingDaily, contains('"sensing-features-v2"'));
    expect(sensingDaily, contains('"screen_on_seconds"'));
    expect(sensingDaily, contains('"app_productivity_seconds"'));
    expect(sensingDaily, contains('"step_delta"'));
    expect(sensingDaily, contains('"300"'));
    final dailyCells = sensingDaily
        .trim()
        .split('\n')
        .map(
          (line) =>
              line.trim().substring(1, line.trim().length - 1).split('","'),
        )
        .toList();
    expect(
      dailyCells[1][dailyCells.first.indexOf('app_usage_total_seconds')],
      isEmpty,
    );
    expect(
      utf8.decode(verified.files['tables/sensing_coverage.csv']!),
      contains('app_unverifiable_interval_count'),
    );
    expect(sensingDaily, contains('"20"'));
    final sensingHourly = utf8.decode(
      verified.files['tables/sensing_hourly.csv']!,
    );
    expect(sensingHourly, contains('"local_hour"'));
    expect(sensingHourly, contains('"screen_walking_proxy_seconds"'));
    final sensingCoverage = utf8.decode(
      verified.files['tables/sensing_coverage.csv']!,
    );
    expect(sensingCoverage, contains('"screen_coverage_state"'));
    expect(sensingCoverage, contains('"step_coverage_state"'));
    expect(sensingCoverage, contains('"app_switching_supported"'));
    final derived = '$sensingDaily$sensingHourly$sensingCoverage';
    expect(derived, isNot(contains('packageName')));
    expect(derived, isNot(contains('com.example')));
    final taskAttemptsCsv = utf8.decode(
      verified.files['tables/task_attempts.csv']!,
    );
    expect(
      taskAttemptsCsv,
      startsWith(
        '"event_id","participant_id","deployment_id","battery_id","task_kind","attempt_id","ordinal_day","relative_day","period","source_timestamp","utc_timestamp","source_offset_minutes","schema_version","instrument_version","scoring_version","event_type","payload_json"',
      ),
    );
    expect(
      taskAttemptsCsv,
      contains(
        '"pvt-start-1","DWIE-P001","deployment-1","day-1-morning","pvt","pvt-attempt-1","1","-7","morning"',
      ),
    );
    expect(taskAttemptsCsv, contains('"pvt-b-v1","pvt-summary-v1"'));
    final dictionary = utf8.decode(verified.files['data_dictionary.csv']!);
    expect(dictionary, contains('response_ms <= 355'));
    expect(dictionary, contains('1=0; 2=25; 3=50; 4=75; 5=100'));
    expect(dictionary, contains('Items 10 and 22 excluded'));
    expect(dictionary, contains('Item 10 reverse-scored'));
    expect(
      dictionary,
      contains('rt_interference_ms=incongruent_median_ms-congruent_median_ms'),
    );
    expect(dictionary, contains('accuracy_interference=congruent_accuracy'));
    expect(dictionary, contains('study=7,8,9,11,12,13'));
    expect(dictionary, contains('teachers=20,21,23,24,25'));
    expect(dictionary, contains('sensing-features-v2'));
    expect(
      dictionary,
      contains('cumulative step samples do not establish walking intervals'),
    );
    expect(dictionary, contains('seconds'));

    final pssResponses = utf8.decode(
      verified.files['tables/pss10_responses.csv']!,
    );
    expect(pssResponses, contains('"pss-10-en-v1"'));
    expect(pssResponses, contains('"pss-10-sum-v1"'));
    expect(pssResponses, contains('"reverse_scored"'));
    expect(pssResponses, contains('"scored_value"'));
    expect(pssResponses, isNot(contains('postExperiment')));
    final pssScores = utf8.decode(verified.files['tables/pss10_scores.csv']!);
    expect(pssScores, contains('"total_score"'));
    expect(pssScores, contains('"20"'));

    final vasResponses = utf8.decode(
      verified.files['tables/vas_f_responses.csv']!,
    );
    expect(vasResponses, contains('"left_anchor"'));
    expect(vasResponses, contains('"right_anchor"'));
    expect(vasResponses, contains('"points_0_100"'));
    expect(vasResponses, contains('"preExperiment"'));
    expect(vasResponses, contains('"postExperiment"'));
    final vasScores = utf8.decode(verified.files['tables/vas_f_scores.csv']!);
    expect(vasScores, contains('"fatigue_score"'));
    expect(vasScores, contains('"energy_score"'));
    final timeline = utf8.decode(verified.files['tables/lab_timeline.csv']!);
    expect(timeline, contains('"labExperimentStarted"'));
    expect(timeline, contains('"labExperimentEnded"'));
    expect(timeline, contains('"lab-session-1"'));
    expect(dictionary, contains('PSS-10 total'));
    expect(dictionary, contains('VAS-F fatigue and energy'));
  });

  test('distinguishes wrong passwords and corrupted ciphertext', () async {
    final service = StudyExportService(exportDirectory: directory);
    final path = await service.createExport(
      snapshot,
      password: 'right-password',
    );

    await expectLater(
      service.verifyExport(path, password: 'wrong-password'),
      throwsA(isA<InvalidExportPasswordException>()),
    );

    final file = File(path);
    final bytes = await file.readAsBytes();
    bytes[bytes.length - 1] ^= 1;
    await file.writeAsBytes(bytes, flush: true);
    await expectLater(
      service.verifyExport(path, password: 'right-password'),
      throwsA(isA<CorruptExportException>()),
    );
  });

  test('export does not alter repository records', () async {
    final repository = MemoryStudyRepository();
    await repository.initialize();
    await repository.saveEnrollment(snapshot.enrollment!, snapshot.protocol!);
    for (final event in snapshot.events) {
      await repository.append(event);
    }
    final before = await repository.snapshot();

    await StudyExportService(
      exportDirectory: directory,
    ).createExport(before, password: 'correct horse battery staple');

    final after = await repository.snapshot();
    expect(after.enrollment, before.enrollment);
    expect(after.events, before.events);
  });

  test(
    'verified extraction is atomic and rejects unsafe destinations',
    () async {
      final service = StudyExportService(exportDirectory: directory);
      final exportPath = await service.createExport(
        snapshot,
        password: 'correct horse battery staple',
      );
      final output = Directory('${directory.path}/readable');

      await expectLater(
        service.extractVerifiedExport(
          inputPath: exportPath,
          outputDirectory: output,
          password: 'wrong password',
        ),
        throwsA(isA<InvalidExportPasswordException>()),
      );
      expect(await output.exists(), isFalse);
      expect(await Directory('${output.path}.partial').exists(), isFalse);

      final extracted = await service.extractVerifiedExport(
        inputPath: exportPath,
        outputDirectory: output,
        password: 'correct horse battery staple',
      );
      expect(extracted.path, output.path);
      expect(await File('${output.path}/tables/ema.csv').exists(), isTrue);

      await expectLater(
        service.extractVerifiedExport(
          inputPath: exportPath,
          outputDirectory: output,
          password: 'correct horse battery staple',
        ),
        throwsA(isA<ExportDestinationException>()),
      );
    },
  );
}
