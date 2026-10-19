import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/app/app_runtime.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/encrypted_sqlite_repository.dart';
import 'package:dwie_cams_app/storage/secure_key_store.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/sync/pairing_store.dart';
import 'package:dwie_cams_app/sync/status_sync_coordinator.dart';
import 'package:dwie_cams_app/sync/status_worker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/test_fixtures.dart';

void main() {
  test('compile-time status-only flags enable status and never archive', () {
    final expected = Uri.parse(
      const String.fromEnvironment('DWIE_SYNC_ENDPOINT'),
    );
    expect(createConfiguredPairingClient()?.endpoint, expected);
    expect(createConfiguredStatusClient()?.endpoint, expected);
    expect(createConfiguredFinalArchiveClient(), isNull);
  }, skip: const String.fromEnvironment('DWIE_SYNC_MODE') != 'status-only');

  group('status-only release configuration', () {
    test(
      'HTTPS enables supervised pairing and status without archive transfer',
      () {
        const endpoint = 'https://synthetic.example.invalid';
        final pairing = createConfiguredPairingClient(
          mode: 'status-only',
          endpoint: endpoint,
          store: PairingStore(MemorySecureKeyStore()),
        );
        expect(pairing?.endpoint, Uri.parse(endpoint));
        expect(
          createConfiguredStatusClient(
            mode: 'status-only',
            endpoint: endpoint,
          )?.endpoint,
          Uri.parse(endpoint),
        );
        for (final synthetic in [false, true]) {
          expect(
            createConfiguredFinalArchiveClient(
              mode: 'status-only',
              endpoint: endpoint,
              syntheticEnabled: synthetic,
            ),
            isNull,
          );
        }
      },
    );

    for (final endpoint in [
      '',
      'not a URL',
      'https://',
      'https://[',
      'http://example.org',
      'http://127.0.0.1:4000',
      'https://user:secret@example.org',
      'https://example.org?token=secret',
      'https://example.org#fragment',
    ]) {
      test('invalid status-only endpoint is inert: $endpoint', () {
        for (final synthetic in [false, true]) {
          expect(
            createConfiguredPairingClient(
              mode: 'status-only',
              endpoint: endpoint,
              syntheticEnabled: synthetic,
              store: PairingStore(MemorySecureKeyStore()),
            ),
            isNull,
          );
          expect(
            createConfiguredStatusClient(
              mode: 'status-only',
              endpoint: endpoint,
              syntheticEnabled: synthetic,
            ),
            isNull,
          );
          expect(
            createConfiguredFinalArchiveClient(
              mode: 'status-only',
              endpoint: endpoint,
              syntheticEnabled: synthetic,
            ),
            isNull,
          );
        }
      });
    }
    for (final mode in ['', 'archive', 'status_only']) {
      test('absent or unknown mode cannot enable remote clients: $mode', () {
        for (final synthetic in [false, true]) {
          const endpoint = 'https://synthetic.example.invalid';
          expect(
            createConfiguredPairingClient(
              mode: mode,
              endpoint: endpoint,
              syntheticEnabled: synthetic,
              store: PairingStore(MemorySecureKeyStore()),
            ),
            isNull,
          );
          expect(
            createConfiguredStatusClient(
              mode: mode,
              endpoint: endpoint,
              syntheticEnabled: synthetic,
            ),
            isNull,
          );
          expect(
            createConfiguredFinalArchiveClient(
              mode: mode,
              endpoint: endpoint,
              syntheticEnabled: synthetic,
            ),
            isNull,
          );
        }
      });
    }
  });

  group('remote configuration startup boundary', () {
    // A saved pairing alone must never activate sync in an unconfigured build.
    // The enabled case proves the same runtime and loopback receiver do send.
    for (final mode in [
      'default',
      'no endpoint',
      'no synthetic flag',
      'enabled',
    ]) {
      test(
        '$mode startup, resume and worker honor remote configuration',
        () async {
          sqfliteFfiInit();
          final directory = await Directory.systemTemp.createTemp(
            'dwie-startup-',
          );
          final repository = EncryptedSqliteRepository(
            databaseFactory: databaseFactoryFfi,
            databasePath: '${directory.path}/study.db',
            databaseKey: SecretKey(List.filled(32, 7)),
          );
          final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
          addTearDown(() async {
            await server.close(force: true);
            await repository.close();
            await directory.delete(recursive: true);
          });
          final endpoint = Uri.parse('http://127.0.0.1:${server.port}');
          var requests = 0;
          server.listen((request) async {
            requests++;
            final body =
                jsonDecode(await utf8.decoder.bind(request).join()) as Map;
            request.response.write(
              jsonEncode({
                'acknowledged_revision': body['revision'],
                'received_at': '2026-12-01T08:01:00.000Z',
              }),
            );
            await request.response.close();
          });
          final pairing = PairingStore(MemorySecureKeyStore());
          await repository.initialize();
          await repository.saveEnrollment(
            activeEnrollment,
            const StudyProtocolConfig.phase1(),
          );
          await pairing.save(
            PairingState(
              endpoint: endpoint,
              deploymentId: activeEnrollment.deploymentId,
              token: 'synthetic-startup-token',
            ),
          );
          final client = mode == 'default'
              ? createConfiguredStatusClient()
              : createConfiguredStatusClient(
                  endpoint: mode == 'no endpoint' ? '' : endpoint.toString(),
                  syntheticEnabled: mode != 'no synthetic flag',
                );
          final controller = AppController(
            repository: repository,
            sensingService: FakeSensingService(),
            now: clockAt('2026-12-01T08:00:00+05:30'),
            newId: sequentialIds(),
            appVersion: '1.3.6',
          );
          final sync = StatusSyncCoordinator(
            repository: repository,
            outbox: repository,
            pairingStore: pairing,
            client: client,
            appVersion: '1.3.6',
            now: () => DateTime(2026, 12, 1, 8),
          );
          controller.statusSync = sync;
          try {
            await controller.initialize();
            await controller.onAppResumed();
            final result = await sync.flushPending();
            final workerResult = await runStatusWork(
              repository: repository,
              pairingStore: pairing,
              client: client,
            );
            if (mode == 'enabled') {
              expect(result, SyncResult.received);
              expect(workerResult, SyncResult.received);
              expect(requests, greaterThan(0));
            } else {
              expect(result, SyncResult.notEnabled);
              expect(workerResult, SyncResult.notEnabled);
              expect(requests, 0);
              expect(
                await repository.latestStatus(activeEnrollment.deploymentId),
                isNull,
              );
            }
            expect(controller.isInitialized, isTrue);
            expect(await repository.loadEnrollment(), activeEnrollment);
          } finally {
            await controller.shutdown();
          }
        },
      );
    }
  });

  test('sensing failure does not fail core initialization', () async {
    final controller = AppController(
      repository: await seededRepository(setupComplete: true),
      sensingService: ThrowingSensingService(StateError('wake lock missing')),
      now: clockAt('2026-12-01T08:00:00+05:30'),
      newId: sequentialIds(),
      appVersion: '1.2.0',
    );

    await controller.initializeCore();
    await controller.initializeBackgroundServices();

    expect(controller.isInitialized, isTrue);
    expect(controller.enrollment, activeEnrollment);
    expect(
      controller.collectionHealth.state,
      CollectionHealthState.attentionNeeded,
    );
    expect(controller.collectionHealth.code, 'foreground_service_start_failed');
  });

  test('concurrent collection retries perform one sensing start', () async {
    final pendingStart = Completer<void>();
    final sensing = CountingSensingService(startCompleter: pendingStart);
    final controller = await enrolledController(sensing: sensing);
    await controller.initializeCore();
    await controller.refreshPermissions();

    final retries = <Future<void>>[
      controller.retryCollection(),
      controller.retryCollection(),
    ];
    await Future<void>.delayed(Duration.zero);
    expect(sensing.startCalls, 1);
    pendingStart.complete();
    await Future.wait(retries);
  });

  test(
    'upgrades stored protocol metadata before writing schema 4 events',
    () async {
      final repository = MemoryStudyRepository();
      await repository.initialize();
      const legacyProtocol = StudyProtocolConfig(
        baselineDays: 7,
        followUpDays: 7,
        morningStart: StudyTime(7, 0),
        morningEnd: StudyTime(11, 0),
        eveningStart: StudyTime(18, 0),
        eveningEnd: StudyTime(22, 0),
        schemaVersion: 2,
      );
      await repository.saveEnrollment(activeEnrollment, legacyProtocol);
      await repository.append(
        StudyEvent.create(
          id: 'legacy-event',
          enrollment: activeEnrollment,
          type: EventType.setupCompleted,
          sourceTime: SourceTimestamp.parse('2026-12-01T07:30:00+05:30'),
          appVersion: '1.1.0',
          schemaVersion: 2,
          payload: const <String, Object?>{},
        ),
      );
      final controller = AppController(
        repository: repository,
        sensingService: FakeSensingService(),
        now: clockAt('2026-12-01T08:00:00+05:30'),
        newId: sequentialIds(),
        appVersion: '1.2.0',
      );

      await controller.initializeCore();
      await controller.submitEma(
        EmaResponse(
          period: EmaPeriod.morning,
          scores: const <String, int>{
            'mental_fatigue_now': 4,
            'stress_now': 4,
            'emotional_drain_now': 4,
            'sleep_quality_last_night': 4,
            'capability_for_demands_today': 4,
          },
        ),
      );

      expect((await repository.loadProtocol())!.schemaVersion, 4);
      expect((await repository.events()).first.schemaVersion, 2);
      expect((await repository.events()).last.schemaVersion, 4);
    },
  );

  test(
    'does not start sensing until required activity access is ready',
    () async {
      final sensing = FakeSensingService(
        permissions: <PermissionKind, PermissionState>{
          for (final kind in PermissionKind.values)
            kind: PermissionState.allowed,
          PermissionKind.physicalActivity: PermissionState.needsSetup,
        },
      );
      final controller = await enrolledController(sensing: sensing);

      await controller.initialize();

      expect(sensing.isStarted, isFalse);
      expect(
        controller.collectionHealth.state,
        CollectionHealthState.attentionNeeded,
      );
      expect(controller.collectionHealth.code, 'activity_permission_required');
    },
  );

  test('usage access remains optional for sensing startup', () async {
    final sensing = FakeSensingService(
      permissions: <PermissionKind, PermissionState>{
        for (final kind in PermissionKind.values) kind: PermissionState.allowed,
        PermissionKind.usageAccess: PermissionState.needsSetup,
      },
    );
    final controller = await enrolledController(sensing: sensing);

    await controller.initialize();

    expect(sensing.isStarted, isTrue);
    expect(controller.collectionHealth.state, CollectionHealthState.collecting);
  });
}
