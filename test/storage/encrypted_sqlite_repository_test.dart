import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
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
}
