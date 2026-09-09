import 'dart:io';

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
        StudyEvent.create(
          id: 'ema-1',
          enrollment: enrollment,
          type: EventType.emaSubmitted,
          sourceTime: SourceTimestamp.parse('2026-12-01T09:00:00+05:30'),
          appVersion: '1.0.0',
          payload: const EmaResponse(
            period: EmaPeriod.morning,
            fatigue: 4,
            stress: 3,
            workload: 5,
            sleepQuality: 7,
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
    expect(verified.manifest['schema_version'], 1);
    expect(
      verified.files.keys,
      containsAll(<String>[
        'events/ema.ndjson',
        'events/coverage.ndjson',
        'tables/ema.csv',
        'tables/lab_markers.csv',
        'tables/coverage.csv',
        'tables/permissions.csv',
        'manifest.json',
      ]),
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
}
