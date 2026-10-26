import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:dwie_cams_app/export/study_export_service.dart';
import 'package:dwie_cams_app/storage/encrypted_sqlite_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  final source = Platform.environment['DWIE_TEST_EXPORT_DIR'];
  test(
    'large existing history survives paged reads and responsive export',
    () async {
      sqfliteFfiInit();
      final events = <StudyEvent>[];
      await for (final file in Directory('$source/events').list()) {
        if (file is! File || !file.path.endsWith('.ndjson')) continue;
        for (final line in await file.readAsLines()) {
          if (line.isNotEmpty) {
            events.add(
              StudyEvent.fromJson(
                (jsonDecode(line) as Map).cast<String, Object?>(),
              ),
            );
          }
        }
      }
      final temp = await Directory.systemTemp.createTemp('dwie-history-');
      final repo = EncryptedSqliteRepository(
        databaseFactory: databaseFactoryFfi,
        databasePath: '${temp.path}/study.db',
        databaseKey: SecretKey(List.filled(32, 43)),
      );
      addTearDown(() async {
        await repo.close();
        await temp.delete(recursive: true);
      });
      await repo.initialize();
      final enrollment = Enrollment(
        participantId: events.first.participantId,
        deploymentId: events.first.deploymentId,
        labDate: DateTime(2026, 10, 27),
        enrolledAt: DateTime.utc(2026, 10, 20),
        protocolVersion: '1.4',
      );
      await repo.saveEnrollment(enrollment, const StudyProtocolConfig.phase1());
      for (var i = 0; i < events.length; i += 128) {
        await repo.appendSensingBatch(
          events.sublist(i, (i + 128).clamp(0, events.length)),
        );
      }
      final clock = Stopwatch()..start();
      var ticks = 0;
      final timer = Timer.periodic(
        const Duration(milliseconds: 10),
        (_) => ticks++,
      );
      try {
        final snapshot = await repo.snapshot();
        expect(snapshot.recordCount, events.length);
        expect(
          snapshot.events.map((e) => e.toJson()),
          events.map((e) => e.toJson()),
        );
        final controls = await repo.studyEvents();
        expect(controls.length, lessThan(events.length));
        final export = StudyExportService(
          exportDirectory: Directory('${temp.path}/exports'),
        );
        final file = await export.createExport(
          snapshot,
          password: 'synthetic-test-key',
        );
        expect(ticks, greaterThan(3));
        final elapsed = clock.elapsedMilliseconds;
        timer.cancel();
        final verified = await export.verifyExport(
          file,
          password: 'synthetic-test-key',
        );
        expect(verified.manifest['record_count'], events.length);
        final result = Platform.environment['DWIE_TEST_RESULT'];
        if (result != null) {
          await File(result).writeAsString(
            jsonEncode({
              'records_preserved': events.length,
              'control_records': controls.length,
              'paged_read_and_export_ms_on_host': elapsed,
              'event_loop_ticks': ticks,
              'verified_archive': true,
              'phone_performance_not_measured': true,
            }),
          );
        }
      } finally {
        timer.cancel();
      }
    },
    skip: source == null
        ? 'Set DWIE_TEST_EXPORT_DIR to an authorized decrypted export'
        : false,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
