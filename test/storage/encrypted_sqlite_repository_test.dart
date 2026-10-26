import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dwie_cams_app/export/study_export_service.dart';
import 'package:dwie_cams_app/sensing/app_usage_collector.dart';
import 'package:dwie_cams_app/storage/encrypted_sqlite_repository.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDirectory;
  late String databasePath;
  late SecretKey databaseKey;
  late EncryptedSqliteRepository repository;
  late Enrollment enrollment;
  const protocol = StudyProtocolConfig.phase1();

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    tempDirectory = await Directory.systemTemp.createTemp('dwie-repository-');
    databasePath = path.join(tempDirectory.path, 'study.db');
    databaseKey = SecretKey(List<int>.filled(32, 7));
    repository = EncryptedSqliteRepository(
      databaseFactory: databaseFactoryFfi,
      databasePath: databasePath,
      databaseKey: databaseKey,
      timestampToken: () => '20261201T090000Z',
    );
    enrollment = Enrollment(
      participantId: 'DWIE-P001',
      labDate: DateTime(2026, 12, 8),
      protocolVersion: '1.0',
      deploymentId: 'deployment-1',
      enrolledAt: DateTime.utc(2026, 12, 1, 9),
    );
    await repository.initialize();
  });

  tearDown(() async {
    await repository.close();
    if (tempDirectory.existsSync()) {
      await tempDirectory.delete(recursive: true);
    }
  });

  StudyEvent sensingEvent(String id) => StudyEvent.create(
    id: id,
    enrollment: enrollment,
    type: EventType.appUsage,
    sourceTime: SourceTimestamp.parse('2026-12-01T08:15:00+05:30'),
    appVersion: '1.3.0',
    payload: const <String, Object?>{
      'category': 'productivity',
      'duration_seconds': 60,
    },
  );

  test(
    'paged history preserves all rows while control reads exclude sensing',
    () async {
      final events = List.generate(
        300,
        (i) => StudyEvent.create(
          id: 'native:deployment-1:run:$i',
          enrollment: enrollment,
          type: EventType.steps,
          sourceTime: SourceTimestamp.parse('2026-12-01T09:00:00Z'),
          appVersion: 'test',
          payload: {'steps_since_reboot': i},
        ),
      );
      await repository.appendSensingBatch(events);
      final setup = StudyEvent.create(
        id: 'setup',
        enrollment: enrollment,
        type: EventType.setupCompleted,
        sourceTime: SourceTimestamp.parse('2026-12-01T09:01:00Z'),
        appVersion: 'test',
        payload: {},
      );
      await repository.append(setup);
      expect((await repository.events()).map((e) => e.id), [
        ...events.map((e) => e.id),
        'setup',
      ]);
      expect((await repository.studyEvents()).map((e) => e.id), ['setup']);
      expect(await repository.eventIds(), {
        ...events.map((e) => e.id),
        'setup',
      });
      expect((await repository.snapshot()).recordCount, 301);
      expect(await repository.eventCount(), 301);
      await repository.close();
      await repository.initialize();
      expect((await repository.events()).length, 301);
    },
  );

  test(
    'sensing batches roll back every insert on existing or internal duplicates',
    () async {
      await expectLater(
        (repository as SensingBatchRepository).appendSensingBatch([
          sensingEvent('new'),
          sensingEvent('new'),
          sensingEvent('checkpoint'),
        ]),
        throwsA(isA<DuplicateEventException>()),
      );
      expect(await repository.events(), isEmpty);
      final existing = sensingEvent('existing');
      await repository.append(existing);
      for (final batch in <List<StudyEvent>>[
        [sensingEvent('new'), existing, sensingEvent('checkpoint')],
        [sensingEvent('new'), sensingEvent('new'), sensingEvent('checkpoint')],
      ]) {
        await expectLater(
          (repository as SensingBatchRepository).appendSensingBatch(batch),
          throwsA(isA<DuplicateEventException>()),
        );
        expect(await repository.events(), [existing]);
      }
    },
  );

  test(
    'encrypted sensing batch survives restart without plaintext payloads',
    () async {
      final batch = [
        sensingEvent('segment'),
        StudyEvent.create(
          id: 'checkpoint',
          enrollment: enrollment,
          type: EventType.collectionHealth,
          sourceTime: SourceTimestamp.parse('2026-12-01T08:15:00+05:30'),
          appVersion: '1.3.0',
          payload: const {'status': 'app_usage_checkpoint', 'cursor': 1234},
        ),
      ];
      await (repository as SensingBatchRepository).appendSensingBatch(batch);
      await repository.close();
      final bytes = await File(databasePath).readAsBytes();
      final raw = utf8.decode(bytes, allowMalformed: true);
      expect(raw, isNot(contains('productivity')));
      expect(raw, isNot(contains('app_usage_checkpoint')));
      await repository.initialize();
      expect(
        (await repository.events()).map((event) => event.toJson()).toList(),
        batch.map((event) => event.toJson()).toList(),
      );
    },
  );

  test(
    'memory sensing batches validate all IDs before changing records',
    () async {
      final memory = MemoryStudyRepository();
      final existing = sensingEvent('existing');
      await memory.append(existing);
      final atomic = memory as SensingBatchRepository;
      for (final batch in <List<StudyEvent>>[
        [sensingEvent('new'), existing],
        [sensingEvent('new'), sensingEvent('new')],
      ]) {
        await expectLater(
          atomic.appendSensingBatch(batch),
          throwsA(isA<DuplicateEventException>()),
        );
        expect(await memory.events(), [existing]);
      }
      final batch = [sensingEvent('segment'), sensingEvent('checkpoint')];
      await atomic.appendSensingBatch(batch);
      expect(await memory.events(), [existing, ...batch]);
    },
  );

  test(
    'large sensing batches are atomic without SQLite binding limits',
    () async {
      final batch = List.generate(
        300,
        (index) => sensingEvent("segment'$index"),
      );
      await expectLater(
        (repository as SensingBatchRepository).appendSensingBatch([
          ...batch,
          batch.last,
        ]),
        throwsA(isA<DuplicateEventException>()),
      );
      expect(await repository.events(), isEmpty);
      await (repository as SensingBatchRepository).appendSensingBatch(batch);
      expect(
        (await repository.events()).map((event) => event.id),
        batch.map((event) => event.id),
      );
      await repository.close();
      await repository.initialize();
      expect((await repository.events()).length, batch.length);
    },
  );

  test(
    'collector checkpoints and fractional CSV survive encrypted restart',
    () async {
      await repository.saveEnrollment(enrollment, protocol);
      final start = enrollment.enrolledAt;
      await AppUsageCollector(
        repository: repository,
        enrollment: enrollment,
        appVersion: '1.3.8',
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
      await repository.close();
      final rawDatabase = utf8.decode(
        await File(databasePath).readAsBytes(),
        allowMalformed: true,
      );
      expect(rawDatabase, isNot(contains('android_usage_events_v2')));
      expect(rawDatabase, isNot(contains('app_usage_checkpoint')));
      await repository.initialize();
      final saved = await repository.snapshot();
      expect(saved.recordCount, 3);
      expect(
        saved.events
            .where((event) => event.type == EventType.collectionHealth)
            .single
            .payload['checkpoint_committed'],
        isTrue,
      );
      final service = StudyExportService(
        exportDirectory: Directory(path.join(tempDirectory.path, 'exports')),
      );
      final output = await service.createExport(
        saved,
        password: 'synthetic test password',
      );
      final verified = await service.verifyExport(
        output,
        password: 'synthetic test password',
      );
      expect(verified.manifest['record_count'], 3);
      final raw = utf8.decode(verified.files['events/sensing.ndjson']!);
      expect(raw, contains('android_usage_events_v2'));
      expect(raw, contains('0.6'));
      expect(raw, isNot(contains('packageName')));
      final rows = utf8
          .decode(verified.files['tables/sensing_daily.csv']!)
          .trim()
          .split('\n')
          .map((line) => line.substring(1, line.length - 1).split('","'))
          .toList();
      expect(rows[1][rows.first.indexOf('app_usage_total_seconds')], '1.2');
      expect(
        rows[1][rows.first.indexOf('feature_version')],
        'sensing-features-v2',
      );
    },
  );

  test('stores enrollment and append-only events across restart', () async {
    final event = StudyEvent.create(
      id: 'event-1',
      enrollment: enrollment,
      type: EventType.emaSubmitted,
      sourceTime: SourceTimestamp.parse('2026-12-01T08:15:00+05:30'),
      appVersion: '1.0.0',
      payload: const <String, Object?>{'fatigue': 4},
    );

    await repository.saveEnrollment(enrollment, protocol);
    await repository.append(event);

    expect(await repository.loadEnrollment(), enrollment);
    expect(await repository.loadProtocol(), protocol);
    expect(await repository.events(), <StudyEvent>[event]);
    expect((await repository.snapshot()).recordCount, 1);
    await expectLater(
      repository.append(event),
      throwsA(isA<DuplicateEventException>()),
    );

    await repository.close();
    repository = EncryptedSqliteRepository(
      databaseFactory: databaseFactoryFfi,
      databasePath: databasePath,
      databaseKey: databaseKey,
      timestampToken: () => '20261201T090000Z',
    );
    await repository.initialize();

    expect(await repository.loadEnrollment(), enrollment);
    expect(await repository.events(), <StudyEvent>[event]);
  });

  test(
    'does not place participant or EMA values in database plaintext',
    () async {
      await repository.saveEnrollment(enrollment, protocol);
      await repository.append(
        StudyEvent.create(
          id: 'event-1',
          enrollment: enrollment,
          type: EventType.emaSubmitted,
          sourceTime: SourceTimestamp.parse('2026-12-01T08:15:00+05:30'),
          appVersion: '1.0.0',
          payload: const <String, Object?>{'fatigue': 4},
        ),
      );

      final rawDatabase = await databaseFactoryFfi.openDatabase(databasePath);
      final rows = <Map<String, Object?>>[
        ...await rawDatabase.query('metadata'),
        ...await rawDatabase.query('events'),
      ];
      await rawDatabase.close();
      final rawText = rows
          .expand((Map<String, Object?> row) => row.values)
          .map((Object? value) {
            if (value is Uint8List) {
              return utf8.decode(value, allowMalformed: true);
            }
            return value.toString();
          })
          .join('|');

      expect(rawText, isNot(contains('DWIE-P001')));
      expect(rawText, isNot(contains('fatigue')));
    },
  );

  test(
    'archives a deployment before returning to an empty repository',
    () async {
      await repository.saveEnrollment(enrollment, protocol);
      await repository.append(
        StudyEvent.create(
          id: 'event-1',
          enrollment: enrollment,
          type: EventType.labStarted,
          sourceTime: SourceTimestamp.parse('2026-12-08T09:00:00+05:30'),
          appVersion: '1.0.0',
          payload: const <String, Object?>{},
        ),
      );

      final archivePath = await repository.archiveAndReset();

      expect(File(archivePath).existsSync(), isTrue);
      expect(path.basename(archivePath), contains('deployment-1'));
      expect(await repository.loadEnrollment(), isNull);
      expect(await repository.events(), isEmpty);
    },
  );

  test(
    'reopens and exports schema 3 and schema 4 events without reinterpretation',
    () async {
      await repository.saveEnrollment(
        enrollment,
        const StudyProtocolConfig(
          baselineDays: 7,
          followUpDays: 7,
          morningStart: StudyTime(7, 0),
          morningEnd: StudyTime(11, 0),
          eveningStart: StudyTime(18, 0),
          eveningEnd: StudyTime(22, 0),
          schemaVersion: 3,
        ),
      );
      final legacy = StudyEvent.create(
        id: 'schema-3-event',
        enrollment: enrollment,
        type: EventType.screen,
        sourceTime: SourceTimestamp.parse('2026-12-01T08:15:00+05:30'),
        appVersion: '1.2.0',
        schemaVersion: 3,
        payload: const <String, Object?>{'state': 'unlocked'},
      );
      final current = StudyEvent.create(
        id: 'schema-4-event',
        enrollment: enrollment,
        type: EventType.appUsage,
        sourceTime: SourceTimestamp.parse('2026-12-01T08:30:00+05:30'),
        appVersion: '1.3.0',
        payload: const <String, Object?>{
          'category': 'productivity',
          'duration_seconds': 60,
          'interval_start': '2026-12-01T02:45:00.000Z',
          'interval_end': '2026-12-01T03:00:00.000Z',
          'interval_key': 'migration:productivity',
        },
      );
      await repository.append(legacy);
      await repository.append(current);

      await repository.close();
      repository = EncryptedSqliteRepository(
        databaseFactory: databaseFactoryFfi,
        databasePath: databasePath,
        databaseKey: databaseKey,
        timestampToken: () => '20261201T090000Z',
      );
      await repository.initialize();
      final reopened = await repository.events();

      expect(reopened.map((event) => event.schemaVersion), <int>[3, 4]);
      expect(reopened.first.payload, const <String, Object?>{
        'state': 'unlocked',
      });
      expect(reopened.last.payload['interval_key'], 'migration:productivity');

      final exporter = StudyExportService(
        exportDirectory: Directory(path.join(tempDirectory.path, 'exports')),
      );
      final exportPath = await exporter.createExport(
        await repository.snapshot(),
        password: 'correct horse battery staple',
      );
      final verified = await exporter.verifyExport(
        exportPath,
        password: 'correct horse battery staple',
      );
      expect(verified.manifest['schema_versions'], <Object?>[3, 4]);
    },
  );
}
