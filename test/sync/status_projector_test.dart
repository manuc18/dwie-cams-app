import 'dart:convert';
import 'dart:io';

import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/study/task_schedule.dart';
import 'package:dwie_cams_app/sync/status_projector.dart';
import 'package:dwie_cams_app/sync/status_v1.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_fixtures.dart';

void main() {
  test('DTO matches the platform Task 1 accepted snake-case golden', () {
    final golden = jsonDecode(
      File('test/sync/fixtures/status_v1.json').readAsStringSync(),
    );
    final status = StatusV1(
      participantId: 'SYNTHETIC-001',
      deploymentId: 'synthetic-deployment-001',
      protocolVersion: 'dwie-v1',
      appVersion: '1.0.0',
      revision: 1,
      sourceAt: DateTime.utc(2026, 10, 15, 6),
      phase: StudyPhase.baseline,
      studyDay: 1,
      tasks: const [
        StatusTask(
          day: 1,
          period: StatusTaskPeriod.morning,
          kind: StatusTaskKind.ema,
          state: StatusTaskState.completed,
        ),
        StatusTask(
          day: 1,
          period: StatusTaskPeriod.morning,
          kind: StatusTaskKind.pvt,
          state: StatusTaskState.due,
        ),
        StatusTask(
          day: 1,
          period: StatusTaskPeriod.evening,
          kind: StatusTaskKind.cbiS,
          state: StatusTaskState.notYetDue,
        ),
      ],
      collectionState: CollectionHealthState.collecting,
      permissionHealth: const {
        PermissionKind.notifications: PermissionState.allowed,
        PermissionKind.physicalActivity: PermissionState.allowed,
        PermissionKind.usageAccess: PermissionState.needsSetup,
        PermissionKind.batteryOptimization: PermissionState.unavailable,
      },
    );
    expect(status.toJson(), golden);
  });
  Map<String, Object?> project(
    DateTime now, [
    List<StudyEvent> events = const [],
  ]) => projectStatus(
    RepositorySnapshot(
      enrollment: activeEnrollment,
      protocol: const StudyProtocolConfig.phase1(),
      events: events,
    ),
    now,
    const CollectionHealth(
      state: CollectionHealthState.collecting,
      message: 'private sensor detail',
    ),
    {
      PermissionKind.notifications: PermissionState.allowed,
      PermissionKind.usageAccess: PermissionState.needsSetup,
    },
    7,
    appVersion: '1.3.5',
  ).toJson();

  List<Map<String, Object?>> tasks(Map<String, Object?> json) =>
      (json['tasks']! as List).cast<Map<String, Object?>>();

  StudyEvent event(EventType type, int day, Map<String, Object?> payload) =>
      StudyEvent.create(
        id: '$type-$day',
        enrollment: activeEnrollment,
        type: type,
        sourceTime: SourceTimestamp.parse(
          '2026-12-${day.toString().padLeft(2, '0')}T08:00:00+05:30',
        ),
        appVersion: '1.3.5',
        payload: payload,
      );

  test('all 15 days follow task schedule, including five lab-day items', () {
    final rows = tasks(project(DateTime(2026, 12, 1, 8)));
    expect(rows.length, 68);
    for (var day = 1; day <= 15; day++) {
      for (final period in EmaPeriod.values) {
        final actual = rows
            .where((t) => t['day'] == day && t['period'] == period.name)
            .map((t) => t['kind'])
            .toList();
        expect(
          actual,
          const StudyTaskSchedule()
              .planForOrdinal(day, period)
              .tasks
              .map((k) => k == TaskKind.cbiS ? 'cbi_s' : k.name)
              .toList(),
        );
      }
    }
    expect(
      rows
          .where((t) => t['day'] == 8)
          .map((t) => '${t['period']}:${t['kind']}'),
      [
        'evening:cbi_s',
        'lab:pss10_pre',
        'lab:vas_f_pre',
        'lab:vas_f_post',
        'lab:lab_session',
      ],
    );
    expect(rows.where((t) => t['day'] == 1).map((t) => t['kind']), [
      'ema',
      'pvt',
      'ema',
      'pvt',
      'cbi_s',
    ]);
    expect(rows.where((t) => t['day'] == 15).map((t) => t['kind']), [
      'ema',
      'pvt',
      'ema',
      'pvt',
    ]);
  });

  test('upgraded phone reports the new lab task without exporting ratings', () {
    final enrollment = Enrollment(
      participantId: activeEnrollment.participantId,
      labDate: activeEnrollment.labDate,
      protocolVersion: '1.4',
      deploymentId: activeEnrollment.deploymentId,
      enrolledAt: activeEnrollment.enrolledAt,
    );
    StudyEvent labEvent(EventType type, Map<String, Object?> payload) =>
        StudyEvent.create(
          id: type.name,
          enrollment: enrollment,
          type: type,
          sourceTime: SourceTimestamp.parse('2026-12-08T11:00:00+05:30'),
          appVersion: '1.3.13',
          payload: payload,
        );
    Map<String, Object?> status(List<StudyEvent> events) => projectStatus(
      RepositorySnapshot(
        enrollment: enrollment,
        protocol: const StudyProtocolConfig.phase1(),
        events: events,
      ),
      DateTime(2026, 12, 8, 12),
      const CollectionHealth(state: CollectionHealthState.collecting),
      const {},
      1,
    ).toJson();
    final legacy = status(const []);
    expect(
      tasks(legacy).where((row) => row['kind'] == 'post_task_rating'),
      isEmpty,
    );
    final upgraded = status([
      labEvent(EventType.labProtocolUpgraded, const {}),
      labEvent(EventType.postTaskRatingSubmitted, const {
        'responses': {'1': 4, '2': 3, '3': 2, '4': 1, '5': 0},
      }),
    ]);
    expect(upgraded['protocol_version'], '1.5');
    expect(
      tasks(
        upgraded,
      ).singleWhere((row) => row['kind'] == 'post_task_rating')['state'],
      'completed',
    );
    expect(upgraded.toString(), isNot(contains('responses')));
  });

  test('local window boundaries yield not yet due, due, then missed', () {
    for (final (time, state) in [
      (DateTime(2026, 12, 1, 6, 59), 'not_yet_due'),
      (DateTime(2026, 12, 1, 7), 'due'),
      (DateTime(2026, 12, 1, 11), 'due'),
      (DateTime(2026, 12, 1, 11, 0, 1), 'missed'),
    ]) {
      expect(tasks(project(time)).first['state'], state);
    }
  });

  test(
    'only completion events complete tasks and answer contents never leave phone',
    () {
      final json = project(DateTime(2026, 12, 1, 23), [
        event(EventType.emaSubmitted, 1, {
          'period': 'morning',
          'responses': {'stress': 5},
        }),
        event(EventType.taskAborted, 1, {
          'period': 'morning',
          'task_kind': 'pvt',
          'score': 99,
        }),
        event(EventType.questionnaireDraftSaved, 1, {
          'period': 'evening',
          'task_kind': 'ema',
          'answers': [1],
        }),
        event(EventType.appUsage, 1, {
          'package_name': 'private.app',
          'raw_sensor': [42],
        }),
      ]);
      expect(tasks(json).take(3).map((t) => t['state']), [
        'completed',
        'missed',
        'missed',
      ]);
      expect(json.keys.toSet(), {
        'schema_version',
        'participant_id',
        'deployment_id',
        'protocol_version',
        'app_version',
        'revision',
        'source_at',
        'phase',
        'study_day',
        'tasks',
        'collection_state',
        'permission_health',
      });
      for (final row in tasks(json)) {
        expect(row.keys.toSet(), {'day', 'period', 'kind', 'state'});
      }
      for (final forbidden in [
        'responses',
        'stress',
        'score',
        'answers',
        'private.app',
        'raw_sensor',
        'private sensor',
      ]) {
        expect(jsonEncode(json), isNot(contains(forbidden)));
      }
      expect(json['permission_health'], {
        'notifications': 'allowed',
        'physical_activity': 'unavailable',
        'usage_access': 'needs_setup',
        'battery_optimization': 'unavailable',
      });
      expect(json['revision'], 7);
      expect(json['app_version'], '1.3.5');
      expect(DateTime.parse(json['source_at']! as String).isUtc, isTrue);
    },
  );

  test(
    'late recorded EMA miss targets original window and completion wins',
    () {
      final rows = tasks(
        project(DateTime(2026, 12, 2, 8), [
          event(EventType.emaMissed, 2, {
            'ordinal_day': 1,
            'relative_day': -7,
            'period': 'morning',
          }),
          event(EventType.emaSubmitted, 1, {'period': 'morning'}),
        ]),
      );
      expect(rows.first['state'], 'completed');
      expect(rows.firstWhere((t) => t['day'] == 2)['state'], 'due');
    },
  );

  test('lab assessments are matched by event and assessment phase', () {
    final rows = tasks(
      project(DateTime(2026, 12, 8, 12), [
        event(EventType.pss10Submitted, 8, {
          'answers': [5],
        }),
        event(EventType.vasFSubmitted, 8, {
          'assessment_phase': 'preExperiment',
          'score': 80,
        }),
        event(EventType.labExperimentEnded, 8, {}),
      ]),
    ).where((t) => t['period'] == 'lab').toList();
    expect(rows.map((t) => t['state']), [
      'completed',
      'completed',
      'due',
      'due',
    ]);
    final finished = tasks(
      project(DateTime(2026, 12, 9), [
        event(EventType.vasFSubmitted, 8, {
          'assessment_phase': 'postExperiment',
        }),
        event(EventType.labEnded, 8, {}),
      ]),
    ).where((t) => t['period'] == 'lab');
    expect(finished.map((t) => t['state']), [
      'missed',
      'missed',
      'completed',
      'completed',
    ]);
  });

  test(
    'pre-study and complete have null day; active phases use ordinal days',
    () {
      for (final (date, phase, day) in [
        (DateTime(2026, 11, 30), 'pre_study', null),
        (DateTime(2026, 12, 1), 'baseline', 1),
        (DateTime(2026, 12, 8), 'lab', 8),
        (DateTime(2026, 12, 15), 'follow_up', 15),
        (DateTime(2026, 12, 16), 'complete', null),
      ]) {
        final json = project(date);
        expect(json['phase'], phase);
        expect(json['study_day'], day);
      }
    },
  );

  test(
    'uninitialized snapshot and non-positive revision cannot produce status',
    () {
      expect(
        () => projectStatus(
          const RepositorySnapshot(
            enrollment: null,
            protocol: null,
            events: [],
          ),
          DateTime(2026),
          const CollectionHealth(state: CollectionHealthState.notStarted),
          {},
          1,
        ),
        throwsStateError,
      );
      expect(
        () => projectStatus(
          RepositorySnapshot(
            enrollment: activeEnrollment,
            protocol: const StudyProtocolConfig.phase1(),
            events: [],
          ),
          DateTime(2026),
          const CollectionHealth(state: CollectionHealthState.notStarted),
          {},
          0,
        ),
        throwsArgumentError,
      );
    },
  );
}
