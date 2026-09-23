import 'dart:io';
import 'dart:convert';

import 'package:dwie_cams_app/export/study_export_service.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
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
          payload: const <String, Object?>{
            'level_percent': 82,
            'charging_state': 'charging',
          },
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
          },
        ),
      ],
    );
  });

  tearDown(() => directory.delete(recursive: true));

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
    expect(verified.manifest['schema_version'], 3);
    expect(verified.manifest['schema_versions'], <Object?>[1, 2, 3]);
    expect(
      verified.files.keys,
      containsAll(<String>[
        'events/ema.ndjson',
        'events/coverage.ndjson',
        'tables/ema.csv',
        'tables/lab_markers.csv',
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
        '"event_id","study_day","period","schema_version","question_id","question_text","score","source_timestamp"',
      ),
    );
    expect(emaCsv, contains('"ema-legacy","-7","morning","1","fatigue"'));
    expect(
      emaCsv,
      contains(
        '"ema-v2","-7","morning","2","sleep_quality_last_night","How well did you sleep last night?","8"',
      ),
    );
    final sensingCsv = utf8.decode(verified.files['tables/sensing.csv']!);
    expect(sensingCsv, contains('"battery-1"'));
    expect(sensingCsv, contains('"level_percent","82","percent"'));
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
