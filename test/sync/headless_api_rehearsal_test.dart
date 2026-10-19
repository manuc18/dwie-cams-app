import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:dwie_cams_app/export/study_export_service.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/encrypted_sqlite_repository.dart';
import 'package:dwie_cams_app/storage/export_passphrase_store.dart';
import 'package:dwie_cams_app/storage/secure_key_store.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/sync/final_archive_client.dart';
import 'package:dwie_cams_app/sync/pairing_store.dart';
import 'package:dwie_cams_app/sync/status_client.dart';
import 'package:dwie_cams_app/sync/status_projector.dart';
import 'package:dwie_cams_app/sync/status_sync_coordinator.dart';
import 'package:dwie_cams_app/sync/status_worker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Invoked by the platform's headless_worker.test.ts with a disposable real API.
void main() {
  test(
    'headless completion survives failed export against the real API',
    () async {
      sqfliteFfiInit();
      final endpoint = Uri.parse(
        Platform.environment['DWIE_REHEARSAL_ENDPOINT']!,
      );
      final deployment = Platform.environment['DWIE_REHEARSAL_DEPLOYMENT']!;
      final directory = await Directory.systemTemp.createTemp(
        'dwie-headless-api-',
      );
      final repository = EncryptedSqliteRepository(
        databaseFactory: databaseFactoryFfi,
        databasePath: '${directory.path}/study.db',
        databaseKey: SecretKeyData(List.filled(32, 8)),
      );
      try {
        await repository.initialize();
        await repository.saveEnrollment(
          Enrollment(
            participantId: 'DWIE-P901',
            deploymentId: deployment,
            labDate: DateTime(2026, 12, 8),
            protocolVersion: '1.4',
            enrolledAt: DateTime.utc(2026, 12, 1),
          ),
          const StudyProtocolConfig.phase1(),
        );
        final pairing = PairingStore(MemorySecureKeyStore());
        await pairing.save(
          PairingState(
            endpoint: endpoint,
            deploymentId: deployment,
            token: Platform.environment['DWIE_REHEARSAL_TOKEN']!,
          ),
        );
        final client = StatusClient(
          endpoint: endpoint,
          allowInsecureLocalhost: true,
        );
        await repository.queueStatus(
          deployment,
          (revision, snapshot) => projectStatus(
            snapshot,
            DateTime(2026, 12, 15, 20),
            const CollectionHealth(state: CollectionHealthState.collecting),
            {
              for (final kind in PermissionKind.values)
                kind: PermissionState.allowed,
            },
            revision,
          ),
        );
        expect(
          await runStatusWork(
            repository: repository,
            pairingStore: pairing,
            client: client,
          ),
          SyncResult.received,
        );
        final passwords = MemoryExportPassphraseStore();
        await passwords.saveForDeployment(
          deployment,
          'synthetic-rehearsal-passphrase',
        );
        final exporter = _FailedExport();
        for (var attempt = 0; attempt < 2; attempt++) {
          expect(
            await runDailyStudyWork(
              repository: repository,
              pairingStore: pairing,
              passphraseStore: passwords,
              statusClient: client,
              archiveClient: FinalArchiveClient(
                endpoint: endpoint,
                allowInsecureLocalhost: true,
              ),
              appVersion: '1.3.6',
              exporter: exporter,
              now: () => DateTime(2026, 12, 16),
            ),
            isTrue,
          );
        }
        final latest = (await repository.latestStatus(deployment))!;
        expect(latest.pending, isFalse);
        expect(jsonDecode(latest.payload), containsPair('phase', 'complete'));
        expect(latest.revision, 2);
        expect(exporter.calls, 2);
        expect(
          await repository.events(type: EventType.studyCompleted),
          hasLength(1),
        );
      } finally {
        await repository.close();
        await directory.delete(recursive: true);
      }
    },
    skip: Platform.environment['DWIE_REHEARSAL_ENDPOINT'] == null
        ? 'Run via platform headless_worker.test.ts with DWIE_FLUTTER_WORKTREE and DWIE_FLUTTER_BIN.'
        : false,
  );
}

class _FailedExport implements StudyExporter {
  int calls = 0;
  @override
  Future<String> createExport(snapshot, {required String password}) async {
    calls++;
    throw const FileSystemException('Synthetic export failure');
  }
}
