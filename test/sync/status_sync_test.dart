import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/encrypted_sqlite_repository.dart';
import 'package:dwie_cams_app/storage/secure_key_store.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/sync/pairing_store.dart';
import 'package:dwie_cams_app/sync/status_client.dart';
import 'package:dwie_cams_app/sync/status_outbox.dart';
import 'package:dwie_cams_app/sync/status_projector.dart';
import 'package:dwie_cams_app/sync/status_sync_coordinator.dart';
import 'package:dwie_cams_app/sync/status_worker.dart';
import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/app/app_runtime.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../support/test_fixtures.dart';

void main() {
  late Directory directory;
  late EncryptedSqliteRepository repository;
  late PairingStore pairing;
  late HttpServer server;
  late StatusSyncCoordinator sync;
  late Uri endpoint;
  var responseCode = 200;
  int? ackRevision;
  Completer<void>? firstRequestReceived;
  Completer<void>? firstResponseGate;
  final requests = <Map<String, dynamic>>[];
  const deployment = '123e4567-e89b-42d3-a456-426614174000';
  final key = SecretKey(List.filled(32, 7));
  EncryptedSqliteRepository openRepository() => EncryptedSqliteRepository(
    databaseFactory: databaseFactoryFfi,
    databasePath: '${directory.path}/study.db',
    databaseKey: key,
  );
  StatusSyncCoordinator coordinator() => StatusSyncCoordinator(
    repository: repository,
    outbox: repository,
    pairingStore: pairing,
    client: createConfiguredStatusClient(
      endpoint: endpoint.toString(),
      syntheticEnabled: true,
    ),
    now: () => DateTime(2026, 12, 1, 8),
    appVersion: '1.3.6',
    health: () =>
        const CollectionHealth(state: CollectionHealthState.collecting),
    permissions: () => {
      for (final k in PermissionKind.values) k: PermissionState.allowed,
    },
  );
  setUpAll(sqfliteFfiInit);
  setUp(() async {
    responseCode = 200;
    ackRevision = null;
    firstRequestReceived = null;
    firstResponseGate = null;
    requests.clear();
    directory = await Directory.systemTemp.createTemp('dwie-sync-');
    repository = openRepository();
    await repository.initialize();
    await repository.saveEnrollment(
      Enrollment(
        participantId: 'DWIE-P001',
        deploymentId: deployment,
        labDate: DateTime(2026, 12, 8),
        protocolVersion: '1.0',
        enrolledAt: DateTime.utc(2026, 12, 1),
      ),
      const StudyProtocolConfig.phase1(),
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    endpoint = Uri.parse('http://127.0.0.1:${server.port}');
    server.listen((request) async {
      expect(request.method, 'PUT');
      expect(request.uri.path, '/v1/deployments/$deployment/status');
      expect(request.headers.value('authorization'), 'Bearer synthetic-token');
      final body =
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
      requests.add(body);
      if (body['revision'] == 1 && firstResponseGate != null) {
        firstRequestReceived!.complete();
        await firstResponseGate!.future;
      }
      request.response.statusCode = responseCode;
      request.response.write(
        jsonEncode({
          'acknowledged_revision': ackRevision ?? body['revision'],
          'received_at': '2026-12-01T08:01:00.000Z',
        }),
      );
      await request.response.close();
    });
    pairing = PairingStore(MemorySecureKeyStore());
    await pairing.save(
      PairingState(
        endpoint: endpoint,
        deploymentId: deployment,
        token: 'synthetic-token',
      ),
    );
    sync = coordinator();
  });
  tearDown(() async {
    await server.close(force: true);
    await repository.close();
    await directory.delete(recursive: true);
  });

  test(
    'offline and process recreation preserve exact revision and payload',
    () async {
      await sync.refreshAndQueue();
      final original = (await repository.latestStatus(deployment))!;
      await server.close(force: true);
      expect(await sync.flushPending(), SyncResult.pending);
      await repository.close();
      repository = openRepository();
      await repository.initialize();
      expect(
        (await repository.latestStatus(deployment))!.payload,
        original.payload,
      );
      server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        endpoint.port,
      );
      server.listen((request) async {
        final body =
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>;
        requests.add(body);
        request.response.write(
          jsonEncode({
            'acknowledged_revision': 1,
            'received_at': '2026-12-01T08:01:00Z',
          }),
        );
        await request.response.close();
      });
      sync = coordinator();
      expect(await sync.flushPending(), SyncResult.received);
      expect(requests.single['revision'], 1);
      expect(
        jsonEncode(requests.single),
        jsonEncode(jsonDecode(original.payload)),
      );
      expect((await repository.latestStatus(deployment))!.pending, isFalse);
    },
  );
  test(
    'coalesces latest status and keeps revision after acknowledgment',
    () async {
      await sync.refreshAndQueue();
      await sync.refreshAndQueue();
      expect((await repository.latestStatus(deployment))!.revision, 2);
      expect(await sync.flushPending(), SyncResult.received);
      expect(requests.single['revision'], 2);
      await sync.refreshAndQueue();
      expect((await repository.latestStatus(deployment))!.revision, 3);
      expect(
        (jsonDecode((await repository.latestStatus(deployment))!.payload)
            as Map<String, dynamic>)['app_version'],
        '1.3.6',
      );
    },
  );
  test('worker teardown preserves foreground reads and event writes', () async {
    await sync.refreshAndQueue();
    final worker = await openStatusWorkerRepository(
      factory: databaseFactoryFfi,
      file: File('${directory.path}/study.db'),
      key: key,
    );
    expect(
      await runStatusWork(
        repository: worker,
        pairingStore: pairing,
        client: sync.client,
      ),
      SyncResult.received,
    );
    await worker.close();
    final enrollment = (await repository.loadEnrollment())!;
    await repository.append(
      StudyEvent.create(
        id: 'after-worker-close',
        enrollment: enrollment,
        type: EventType.screen,
        sourceTime: SourceTimestamp.parse('2026-12-01T08:00:00+05:30'),
        appVersion: '1.3.6',
        payload: const {'state': 'unlocked'},
      ),
    );
    expect((await repository.events()).single.id, 'after-worker-close');
    expect((await repository.latestStatus(deployment))!.pending, isFalse);
    final recreated = await openStatusWorkerRepository(
      factory: databaseFactoryFfi,
      file: File('${directory.path}/study.db'),
      key: key,
    );
    expect((await recreated.events()).single.id, 'after-worker-close');
    await recreated.close();
    await sync.refreshAndQueue();
    expect((await repository.latestStatus(deployment))!.revision, 2);
  });
  Future<EncryptedSqliteRepository> gatedRepository(_GateKey gate) =>
      openStatusWorkerRepository(
        factory: databaseFactoryFfi,
        file: File('${directory.path}/study.db'),
        key: gate,
      );
  Future<void> queue(EncryptedSqliteRepository target) => target.queueStatus(
    deployment,
    (revision, snapshot) => projectStatus(
      snapshot,
      DateTime(2026, 12, 1, 8),
      const CollectionHealth(state: CollectionHealthState.collecting),
      const {},
      revision,
      appVersion: '1.3.6',
    ),
  );
  for (final operation in ['acknowledgment', 'projection', 'pending guard']) {
    test('foreground event persists during $operation crypto', () async {
      await sync.refreshAndQueue();
      if (operation == 'pending guard') await sync.flushPending();
      final enrollment = (await repository.loadEnrollment())!;
      final gate = _GateKey(key)..pauseAfter = 0;
      final worker = await gatedRepository(gate);
      final Future<Object?> pending = switch (operation) {
        'acknowledgment' => worker.acknowledgeStatus(
          deployment,
          1,
          DateTime.utc(2026, 12, 1),
        ),
        'projection' => queue(worker).then((_) => null),
        _ => worker.ensureNoPendingStatus().then((_) => null),
      };
      await gate.entered.future;
      Object? appendError;
      try {
        await repository.append(
          StudyEvent.create(
            id: 'overlap-event',
            enrollment: enrollment,
            type: EventType.screen,
            sourceTime: SourceTimestamp.parse('2026-12-01T08:00:00+05:30'),
            appVersion: '1.3.6',
            payload: const {'state': 'unlocked'},
          ),
        );
      } catch (error) {
        appendError = error;
      } finally {
        gate.release.complete();
      }
      await pending;
      await worker.close();
      expect(appendError, isNull);
      expect((await repository.events()).single.id, 'overlap-event');
    });
  }
  test(
    'independent overlapping queues preserve increasing revisions',
    () async {
      await sync.refreshAndQueue();
      final gate = _GateKey(key)..pauseAfter = 0;
      final other = await gatedRepository(gate);
      final pending = queue(other);
      await gate.entered.future;
      Object? queueError;
      try {
        await queue(repository);
      } catch (error) {
        queueError = error;
      } finally {
        gate.release.complete();
      }
      await pending;
      await other.close();
      expect(queueError, isNull);
      expect((await repository.latestStatus(deployment))!.revision, 3);
    },
  );
  test(
    'reset reservation refuses a queue racing its decrypted guard',
    () async {
      await sync.refreshAndQueue();
      await sync.flushPending();
      // Skip the initial precheck and enrollment read; pause the final guard.
      final gate = _GateKey(key)..pauseAfter = 2;
      final resetting = await gatedRepository(gate);
      final reset = resetting.archiveAndReset();
      final rejected = expectLater(
        reset,
        throwsA(isA<PendingStatusException>()),
      );
      await gate.entered.future;
      Object? queueError;
      try {
        await queue(repository);
      } catch (error) {
        queueError = error;
      } finally {
        gate.release.complete();
      }
      await rejected;
      await resetting.close();
      expect(queueError, isNull);
      expect((await repository.latestStatus(deployment))!.revision, 2);
      expect((await repository.latestStatus(deployment))!.pending, isTrue);
      expect((await repository.loadEnrollment())!.deploymentId, deployment);
    },
  );
  test(
    'reset winning against a prepared queue prevents an orphan pending row',
    () async {
      await sync.refreshAndQueue();
      await sync.flushPending();
      final gate = _GateKey(key)..pauseAfter = 0;
      final preparing = await gatedRepository(gate);
      final pending = queue(preparing);
      final rejected = expectLater(pending, throwsStateError);
      await gate.entered.future;
      late String archivedPath;
      try {
        archivedPath = await repository.archiveAndReset();
      } finally {
        gate.release.complete();
      }
      await rejected;
      expect((await preparing.latestStatus(deployment))!.pending, isFalse);
      await preparing.close();
      expect(File(archivedPath).existsSync(), isTrue);
      expect(await repository.loadEnrollment(), isNull);
      expect(await repository.latestStatus(deployment), isNull);
    },
  );
  test(
    'acknowledgment cannot overwrite a revision queued during crypto',
    () async {
      await sync.refreshAndQueue();
      final gate = _GateKey(key)..pauseAfter = 0;
      final worker = await gatedRepository(gate);
      final acknowledgment = worker.acknowledgeStatus(
        deployment,
        1,
        DateTime.utc(2026, 12, 1),
      );
      await gate.entered.future;
      try {
        await queue(repository);
      } finally {
        gate.release.complete();
      }
      expect(await acknowledgment, isFalse);
      await worker.close();
      final latest = (await repository.latestStatus(deployment))!;
      expect(latest.revision, 2);
      expect(latest.pending, isTrue);
    },
  );
  test(
    'interrupted reset reservation recovers after repository recreation',
    () async {
      final enrollment = (await repository.loadEnrollment())!;
      await repository.append(
        StudyEvent.create(
          id: 'preserved-before-reset',
          enrollment: enrollment,
          type: EventType.screen,
          sourceTime: SourceTimestamp.parse('2026-12-01T08:00:00+05:30'),
          appVersion: '1.3.6',
          payload: const {'state': 'unlocked'},
        ),
      );
      await sync.refreshAndQueue();
      await sync.flushPending();
      final raw = await databaseFactoryFfi.openDatabase(
        '${directory.path}/study.db',
        options: OpenDatabaseOptions(singleInstance: false),
      );
      // Persist exactly the state left by death after reservation, before rename.
      await raw.insert('status_control', {'key': 'resetting'});
      await raw.close();
      await repository.close();
      repository = openRepository();
      await repository.initialize();
      final archivePath = await repository.archiveAndReset();
      final archive = EncryptedSqliteRepository(
        databaseFactory: databaseFactoryFfi,
        databasePath: archivePath,
        databaseKey: key,
        singleInstance: false,
      );
      await archive.initialize();
      expect((await archive.loadEnrollment())!.deploymentId, deployment);
      expect((await archive.events()).single.id, 'preserved-before-reset');
      expect((await archive.latestStatus(deployment))!.pending, isFalse);
      await archive.close();
      expect(await repository.loadEnrollment(), isNull);
      const nextDeployment = '123e4567-e89b-42d3-a456-426614174001';
      await repository.saveEnrollment(
        Enrollment(
          participantId: 'DWIE-P002',
          deploymentId: nextDeployment,
          labDate: DateTime(2026, 12, 8),
          protocolVersion: '1.0',
          enrolledAt: DateTime.utc(2026, 12, 1),
        ),
        const StudyProtocolConfig.phase1(),
      );
      await repository.queueStatus(
        nextDeployment,
        (revision, snapshot) => projectStatus(
          snapshot,
          DateTime(2026, 12, 1, 8),
          const CollectionHealth(state: CollectionHealthState.collecting),
          const {},
          revision,
        ),
      );
      expect((await repository.latestStatus(nextDeployment))!.revision, 1);
      expect((await repository.latestStatus(nextDeployment))!.pending, isTrue);
    },
  );
  test(
    'independent live resets cannot both own the archive operation',
    () async {
      await sync.refreshAndQueue();
      await sync.flushPending();
      final gate = _GateKey(key)..pauseAfter = 0;
      final first = await gatedRepository(gate);
      final firstResult = first.archiveAndReset().then<Object?>(
        (value) => value,
        onError: (Object error) => error,
      );
      await gate.entered.future;
      Object? secondError;
      try {
        await repository.archiveAndReset();
      } catch (error) {
        secondError = error;
      } finally {
        gate.release.complete();
      }
      final result = await firstResult;
      await first.close();
      expect(secondError, isA<StateError>());
      expect(result, isA<String>());
      expect(File(result as String).existsSync(), isTrue);
    },
  );
  test('reset refuses WAL without renaming or clearing its data', () async {
    final raw = await databaseFactoryFfi.openDatabase(
      '${directory.path}/study.db',
      options: OpenDatabaseOptions(singleInstance: false),
    );
    expect(
      (await raw.rawQuery('PRAGMA journal_mode = WAL')).single.values.single,
      'wal',
    );
    await expectLater(repository.archiveAndReset(), throwsStateError);
    expect((await repository.loadEnrollment())!.deploymentId, deployment);
    expect(await raw.query('status_control'), isEmpty);
    await raw.close();
  });
  test('worker acknowledgment cannot mutate a reserved archive', () async {
    await sync.refreshAndQueue();
    await sync.flushPending();
    final raw = await databaseFactoryFfi.openDatabase(
      '${directory.path}/study.db',
      options: OpenDatabaseOptions(singleInstance: false),
    );
    await raw.insert('status_control', {'key': 'resetting'});
    final before = await repository.latestStatus(deployment);
    expect(
      await repository.acknowledgeStatus(deployment, 1, DateTime.utc(2027)),
      isFalse,
    );
    expect(
      (await repository.latestStatus(deployment))!.receivedAt,
      before!.receivedAt,
    );
    await raw.close();
  });
  test(
    'active PUT drains newer queued status without another lifecycle trigger',
    () async {
      firstRequestReceived = Completer<void>();
      firstResponseGate = Completer<void>();
      await sync.refreshAndQueue();
      final initialFlush = sync.flushPending();
      await firstRequestReceived!.future;
      await sync.refreshAndQueue();
      final joinedFlush = sync.flushPending();
      firstResponseGate!.complete();
      expect(await initialFlush, SyncResult.received);
      expect(await joinedFlush, SyncResult.received);
      expect(requests.map((request) => request['revision']), [1, 2]);
      expect((await repository.latestStatus(deployment))!.pending, isFalse);
    },
  );
  test(
    'failed active PUT stops draining and retains newest pending status',
    () async {
      firstRequestReceived = Completer<void>();
      firstResponseGate = Completer<void>();
      responseCode = 503;
      await sync.refreshAndQueue();
      final initialFlush = sync.flushPending();
      await firstRequestReceived!.future;
      await sync.refreshAndQueue();
      final joinedFlush = sync.flushPending();
      firstResponseGate!.complete();
      expect(await initialFlush, SyncResult.pending);
      expect(await joinedFlush, SyncResult.pending);
      expect(requests.map((request) => request['revision']), [1]);
      expect((await repository.latestStatus(deployment))!.revision, 2);
      expect((await repository.latestStatus(deployment))!.pending, isTrue);
    },
  );
  test('stale acknowledgment cannot clear a newer revision', () async {
    await sync.refreshAndQueue();
    await sync.refreshAndQueue();
    expect(
      await repository.acknowledgeStatus(deployment, 1, DateTime.utc(2026)),
      isFalse,
    );
    ackRevision = 1;
    expect(await sync.flushPending(), SyncResult.needsAttention);
    expect((await repository.latestStatus(deployment))!.pending, isTrue);
  });
  for (final code in [302, 400, 401, 403, 409, 429, 500]) {
    test('HTTP $code never discards pending status', () async {
      responseCode = code;
      await sync.refreshAndQueue();
      expect(
        await sync.flushPending(),
        code == 429 || code == 500
            ? SyncResult.pending
            : SyncResult.needsAttention,
      );
      expect((await repository.latestStatus(deployment))!.pending, isTrue);
    });
  }
  test('reset refuses pending status without changing enrollment', () async {
    await sync.refreshAndQueue();
    await expectLater(
      repository.archiveAndReset(),
      throwsA(isA<PendingStatusException>()),
    );
    expect((await repository.loadEnrollment())!.deploymentId, deployment);
    expect((await repository.latestStatus(deployment))!.revision, 1);
    await sync.flushPending();
    expect(File(await repository.archiveAndReset()).existsSync(), isTrue);
  });
  test(
    'concurrent queue updates allocate unique increasing revisions',
    () async {
      await Future.wait(List.generate(10, (_) => sync.refreshAndQueue()));
      expect((await repository.latestStatus(deployment))!.revision, 10);
    },
  );
  test('foreign pairing and endpoint do not send or queue', () async {
    await pairing.save(
      PairingState(endpoint: endpoint, deploymentId: 'foreign', token: 'token'),
    );
    await sync.refreshAndQueue();
    expect(await sync.flushPending(), SyncResult.needsAttention);
    expect(await repository.latestStatus(deployment), isNull);
    expect(requests, isEmpty);
  });
  test('disabled sync never reads or sends saved credentials', () async {
    final disabled = StatusSyncCoordinator(
      repository: repository,
      outbox: repository,
      pairingStore: pairing,
      client: null,
      appVersion: '1.3.6',
    );
    await disabled.refreshAndQueue();
    expect(await disabled.flushPending(), SyncResult.notEnabled);
    expect(await repository.latestStatus(deployment), isNull);
  });
  test('HTTP non-loopback and endpoint credentials are rejected', () {
    for (final url in [
      'http://example.com',
      'https://token@example.com',
      'https://example.com?token=secret',
    ]) {
      expect(() => StatusClient(endpoint: Uri.parse(url)), throwsArgumentError);
    }
  });
  test(
    'additive schema upgrade preserves encrypted enrollment and events',
    () async {
      await repository.append(
        StudyEvent.create(
          id: 'legacy-event',
          enrollment: (await repository.loadEnrollment())!,
          type: EventType.screen,
          sourceTime: SourceTimestamp.parse('2026-12-01T08:00:00+05:30'),
          appVersion: '1.3.5',
          payload: const {'state': 'unlocked'},
        ),
      );
      await repository.close();
      final old = await databaseFactoryFfi.openDatabase(
        '${directory.path}/study.db',
      );
      final before = await old.query('events');
      await old.execute('DROP TABLE status_outbox');
      await old.execute('DROP TABLE status_control');
      await old.setVersion(1);
      await old.close();
      repository = openRepository();
      await repository.initialize();
      sync = coordinator();
      await sync.refreshAndQueue();
      final raw = await databaseFactoryFfi.openDatabase(
        '${directory.path}/study.db',
      );
      expect(await raw.query('events'), before);
      final rows = await raw.query('status_outbox');
      expect(rows, hasLength(1));
      expect(rows.single.keys, containsAll(['nonce', 'ciphertext', 'mac']));
      expect(
        utf8.decode(
          rows.single['ciphertext'] as List<int>,
          allowMalformed: true,
        ),
        isNot(contains('DWIE-P001')),
      );
      expect((await repository.events()).single.payload, {'state': 'unlocked'});
      expect((await repository.latestStatus(deployment))!.revision, 1);
    },
  );
  test(
    'daily contact retains observed status and source time after receipt',
    () async {
      await sync.refreshAndQueue();
      Future<SyncResult> work() => runStatusWork(
        repository: repository,
        pairingStore: pairing,
        client: sync.client,
      );
      expect(await work(), SyncResult.received);
      expect(requests.single['revision'], 1);
      expect(await work(), SyncResult.received);
      expect(requests.last['revision'], 1);
      expect(requests.last['study_day'], 1);
      expect(requests.last['collection_state'], 'collecting');
      expect(requests.last, requests.first);
    },
  );
  test(
    'offline silence and reopened worker replay the latest observation unchanged',
    () async {
      await sync.refreshAndQueue();
      final observed = (await repository.latestStatus(deployment))!;
      responseCode = 503;
      expect(await sync.flushPending(), SyncResult.pending);
      await repository.close();
      repository = openRepository();
      await repository.initialize();
      final eventsBefore = await repository.events();
      responseCode = 200;
      for (var attempt = 0; attempt < 2; attempt++) {
        expect(
          await runStatusWork(
            repository: repository,
            pairingStore: pairing,
            client: createConfiguredStatusClient(
              endpoint: endpoint.toString(),
              syntheticEnabled: true,
            ),
          ),
          SyncResult.received,
        );
        final replay = (await repository.latestStatus(deployment))!;
        expect(replay.payload, observed.payload);
        expect(replay.revision, observed.revision);
        expect(requests.last, jsonDecode(observed.payload));
      }
      expect(await repository.events(), eventsBefore);
    },
  );
  test(
    'foreground completion and resume durably queue without waiting for network',
    () async {
      await server.close(force: true);
      final controller = AppController(
        repository: repository,
        sensingService: FakeSensingService(),
        now: clockAt('2026-12-01T08:00:00+05:30'),
        newId: sequentialIds(),
        appVersion: '1.3.6',
        statusSync: sync,
      );
      await controller.initializeCore();
      await controller.submitEma(
        EmaResponse(
          period: EmaPeriod.morning,
          scores: const {
            'mental_fatigue_now': 4,
            'stress_now': 4,
            'emotional_drain_now': 4,
            'sleep_quality_last_night': 4,
            'capability_for_demands_today': 4,
          },
        ),
      );
      var status = (await repository.latestStatus(deployment))!;
      expect(status.pending, isTrue);
      final data = jsonDecode(status.payload) as Map<String, dynamic>;
      final tasks = (data['tasks'] as List).cast<Map<String, dynamic>>();
      expect(
        tasks
            .where(
              (t) =>
                  t['day'] == 1 &&
                  t['kind'] == 'ema' &&
                  t['period'] == 'morning',
            )
            .single['state'],
        'completed',
      );
      final revision = status.revision;
      await controller.onAppResumed();
      status = (await repository.latestStatus(deployment))!;
      expect(status.revision, greaterThan(revision));
      await expectLater(
        controller.archiveAndReset(),
        throwsA(isA<PendingStatusException>()),
      );
      expect(controller.enrollment, isNotNull);
      await controller.shutdown();
    },
  );
}

// Gate real AES key extraction to deterministically overlap independent handles.
class _GateKey extends SecretKey {
  _GateKey(this.delegate) : super.constructor();
  final SecretKey delegate;
  int? pauseAfter;
  final entered = Completer<void>();
  final release = Completer<void>();
  @override
  Future<SecretKeyData> extract() async {
    if (pauseAfter case final remaining?) {
      if (remaining == 0) {
        pauseAfter = null;
        entered.complete();
        await release.future;
      } else {
        pauseAfter = remaining - 1;
      }
    }
    return delegate.extract();
  }
}
