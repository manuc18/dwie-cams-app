import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';

import 'package:dwie_cams_app/export/study_export_service.dart';
import 'package:dwie_cams_app/storage/encrypted_sqlite_repository.dart';
import 'package:dwie_cams_app/storage/export_passphrase_store.dart';
import 'package:dwie_cams_app/storage/secure_key_store.dart';
import 'package:dwie_cams_app/storage/reset_file_lease.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/sync/final_archive_client.dart';
import 'package:dwie_cams_app/sync/final_archive_coordinator.dart';
import 'package:dwie_cams_app/sync/final_archive_outbox.dart';
import 'package:dwie_cams_app/sync/pairing_store.dart';
import 'package:dwie_cams_app/sync/status_worker.dart';
import 'package:dwie_cams_app/sync/status_client.dart';
import 'package:dwie_cams_app/sync/status_projector.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/app/app_runtime.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../support/test_fixtures.dart';

void main() {
  late Directory directory;
  late EncryptedSqliteRepository repository;
  late FinalArchiveOutbox outbox;
  late PairingStore pairing;
  late MemoryExportPassphraseStore passwords;
  late HttpServer server;
  late Uri endpoint;
  late CountingExporter exporter;
  var code = 200;
  var wrongReceipt = false;
  final bodies = <List<int>>[];
  final statuses = <Map<String, dynamic>>[];
  const deployment = '123e4567-e89b-42d3-a456-426614174000';
  final enrollment = Enrollment(
    participantId: 'DWIE-P001',
    deploymentId: deployment,
    labDate: DateTime(2026, 12, 8),
    protocolVersion: '1.4',
    enrolledAt: DateTime.utc(2026, 12, 1),
  );
  final key = SecretKeyData(List.filled(32, 7));
  EncryptedSqliteRepository open() => EncryptedSqliteRepository(
    databaseFactory: databaseFactoryFfi,
    databasePath: '${directory.path}/study.db',
    databaseKey: key,
  );
  FinalArchiveCoordinator coordinator({
    DateTime? now,
    FinalArchiveClient? client,
  }) => FinalArchiveCoordinator(
    repository: repository,
    outbox: outbox,
    pairingStore: pairing,
    passphraseStore: passwords,
    exporter: exporter,
    client:
        client ??
        FinalArchiveClient(endpoint: endpoint, allowInsecureLocalhost: true),
    now: () => now ?? DateTime(2026, 12, 16),
  );
  Future<void> complete() => repository.append(
    StudyEvent.create(
      id: 'complete',
      enrollment: enrollment,
      type: EventType.studyCompleted,
      sourceTime: SourceTimestamp.fromDateTime(DateTime(2026, 12, 16)),
      appVersion: '1.3.6',
      payload: const {},
    ),
  );
  setUpAll(sqfliteFfiInit);
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('dwie-final-');
    repository = open();
    await repository.initialize();
    await repository.saveEnrollment(
      enrollment,
      const StudyProtocolConfig.phase1(),
    );
    outbox = FinalArchiveOutbox.forDatabase('${directory.path}/study.db');
    exporter = CountingExporter(
      StudyExportService(exportDirectory: outbox.stagingDirectory(deployment)),
    );
    passwords = MemoryExportPassphraseStore();
    await passwords.saveForDeployment(
      deployment,
      'synthetic-participant-passphrase',
    );
    code = 200;
    wrongReceipt = false;
    bodies.clear();
    statuses.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    endpoint = Uri.parse('http://127.0.0.1:${server.port}');
    server.listen((request) async {
      if (request.uri.path.endsWith('/status')) {
        final value =
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>;
        statuses.add(value);
        request.response.statusCode = code;
        request.response.write(
          jsonEncode({
            'acknowledged_revision': value['revision'],
            'received_at': '2026-12-16T08:00:00Z',
          }),
        );
        await request.response.close();
        return;
      }
      expect(request.method, 'PUT');
      expect(request.headers.contentType!.mimeType, 'application/octet-stream');
      expect(request.headers.value('authorization'), 'Bearer synthetic-token');
      final bytes = await request.fold<List<int>>(
        [],
        (all, chunk) => all..addAll(chunk),
      );
      expect(request.contentLength, bytes.length);
      final digest = (await Sha256().hash(
        bytes,
      )).bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
      expect(request.uri.path, '/v1/deployments/$deployment/archives/$digest');
      bodies.add(bytes);
      request.response.statusCode = code;
      request.response.write(
        jsonEncode({
          'deploymentId': wrongReceipt ? 'other-deployment' : deployment,
          'sha256': request.uri.pathSegments.last,
          'size': bytes.length,
          'receivedAt': '2026-12-16T08:00:00Z',
          'version': 1,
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
  });
  tearDown(() async {
    await server.close(force: true);
    await repository.close();
    await directory.delete(recursive: true);
  });

  Future<void> startLiveTask() => repository.append(
    StudyEvent.create(
      id: 'live-task',
      enrollment: enrollment,
      type: EventType.taskStarted,
      sourceTime: SourceTimestamp.fromDateTime(DateTime(2026, 12, 8, 8)),
      appVersion: '1.3.6',
      payload: const {
        'attempt_id': 'live',
        'task_kind': 'pvt',
        'plan_id': 'day-8-morning',
      },
    ),
  );

  test(
    'live runtime closes without resume and drains accepted sensing before final export',
    () async {
      var time = DateTime(2026, 12, 15, 23, 59);
      final sensing = _LiveSensing(
        repository,
        enrollment,
        outbox.sensingLeasePath,
      );
      final controller = AppController(
        repository: repository,
        sensingService: sensing,
        now: () => SourceTimestamp.fromDateTime(time),
        newId: sequentialIds(),
        appVersion: '1.3.6',
        finalArchive: coordinator(),
        completionCheckInterval: const Duration(milliseconds: 10),
      );
      try {
        await controller.initialize();
        await controller.completeSetup();
        expect(sensing.accepting, isTrue);
        final accepted = sensing.acceptFinalMeasurement();
        time = DateTime(2026, 12, 16);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(sensing.accepting, isFalse);
        expect(
          await repository.events(type: EventType.studyCompleted),
          isEmpty,
        );
        expect(exporter.calls, 0);
        sensing.releaseWrite.complete();
        await accepted;
        for (
          var i = 0;
          i < 2000 && (await outbox.load(deployment))?.receivedAt == null;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        final item = (await outbox.load(deployment))!;
        expect(item.receivedAt, isNotNull);
        final verified = await StudyExportService(exportDirectory: directory)
            .verifyExport(
              item.file.path,
              password: 'synthetic-participant-passphrase',
            );
        expect(
          verified.files.values.map(utf8.decode).join(),
          contains('accepted-before-closure'),
        );
        expect(
          await repository.events(type: EventType.studyCompleted),
          hasLength(1),
        );
        expect(exporter.calls, 1);
      } finally {
        if (!sensing.releaseWrite.isCompleted) sensing.releaseWrite.complete();
        await controller.shutdown();
      }
    },
  );

  test(
    'headless export failure still queues and retries a completion observation with old health time',
    () async {
      statuses.clear();
      final observed = DateTime(2026, 12, 15, 20);
      await repository.queueStatus(
        deployment,
        (revision, snapshot) => projectStatus(
          snapshot,
          observed,
          const CollectionHealth(state: CollectionHealthState.collecting),
          {
            for (final kind in PermissionKind.values)
              kind: PermissionState.allowed,
          },
          revision,
        ),
      );
      await repository.acknowledgeStatus(deployment, 1, observed.toUtc());
      exporter.fail = true;
      var statusAttemptedBeforeExport = false;
      exporter.beforeCreate = () {
        statusAttemptedBeforeExport =
            statuses.isNotEmpty && statuses.last['phase'] == 'complete';
      };
      code = 503;
      final statusClient = StatusClient(
        endpoint: endpoint,
        allowInsecureLocalhost: true,
      );
      Future<bool> work() => runDailyStudyWork(
        repository: repository,
        pairingStore: pairing,
        passphraseStore: passwords,
        statusClient: statusClient,
        archiveClient: coordinator().client,
        exporter: exporter,
        appVersion: '1.3.6',
        now: () => DateTime(2026, 12, 16),
      );
      expect(await work(), isFalse);
      expect(statusAttemptedBeforeExport, isTrue);
      final queued = (await repository.latestStatus(deployment))!;
      final payload = jsonDecode(queued.payload) as Map<String, dynamic>;
      expect(payload['phase'], 'complete');
      expect(payload['revision'], 2);
      expect(
        payload['source_at'],
        DateTime(2026, 12, 16).toUtc().toIso8601String(),
      );
      expect(payload['health_source_at'], observed.toUtc().toIso8601String());
      expect(payload['collection_state'], 'collecting');
      expect(queued.pending, isTrue);
      code = 200;
      expect(await work(), isTrue);
      final retried = (await repository.latestStatus(deployment))!;
      expect(retried.payload, queued.payload);
      expect(retried.pending, isFalse);
      expect(statuses, [payload, payload]);
      expect(
        await repository.events(type: EventType.studyCompleted),
        hasLength(1),
      );
      expect((await outbox.load(deployment))!.ready, isFalse);
    },
  );

  test(
    'daily headless check preserves live task and is read-only on day 8',
    () async {
      await startLiveTask();
      final worker = await openStatusWorkerRepository(
        factory: databaseFactoryFfi,
        file: File(repository.databasePath),
        key: key,
      );
      final sensing = ResetFileLease.acquire(outbox.sensingLeasePath);
      try {
        expect(
          await runFinalArchiveWork(
            repository: worker,
            pairingStore: pairing,
            passphraseStore: passwords,
            client: coordinator().client,
            exporter: exporter,
            appVersion: '1.3.6',
            now: () => DateTime(2026, 12, 8, 8),
          ),
          FinalArchiveState.notComplete,
        );
        expect(await repository.events(type: EventType.taskAborted), isEmpty);
        expect((await repository.events()).map((event) => event.id), [
          'live-task',
        ]);
        expect(exporter.calls, 0);
        expect(await outbox.load(deployment), isNull);
      } finally {
        sensing.close();
        await worker.close();
      }
    },
  );

  test(
    'headless completion recovers a missing report with archive transport disabled and no key',
    () async {
      statuses.clear();
      await complete(); // A previous worker stopped after durably completing.
      await passwords.clear();
      expect(
        await runDailyStudyWork(
          repository: repository,
          pairingStore: pairing,
          passphraseStore: passwords,
          statusClient: StatusClient(
            endpoint: endpoint,
            allowInsecureLocalhost: true,
          ),
          archiveClient: null,
          appVersion: '1.3.6',
          now: () => DateTime(2026, 12, 17),
        ),
        isTrue,
      );
      expect(statuses.single['phase'], 'complete');
      expect(
        statuses.single['source_at'],
        DateTime(2026, 12, 16).toUtc().toIso8601String(),
      );
      expect((statuses.single['permission_health'] as Map).values.toSet(), {
        'unavailable',
      });
      expect(statuses.single['collection_state'], 'not_started');
      expect(statuses.single, containsPair('health_source_at', null));
      expect(
        await repository.events(type: EventType.studyCompleted),
        hasLength(1),
      );
      expect(await outbox.load(deployment), isNull);
    },
  );

  test(
    'headless finalization never writes while another owner is resetting',
    () async {
      await startLiveTask();
      final worker = await openStatusWorkerRepository(
        factory: databaseFactoryFfi,
        file: File(repository.databasePath),
        key: key,
      );
      final reset = outbox.acquire();
      try {
        expect(
          await runFinalArchiveWork(
            repository: worker,
            pairingStore: pairing,
            passphraseStore: passwords,
            client: coordinator().client,
            exporter: exporter,
            appVersion: '1.3.6',
            now: () => DateTime(2026, 12, 16),
          ),
          FinalArchiveState.pending,
        );
        expect((await repository.events()).map((event) => event.id), [
          'live-task',
        ]);
        expect(await outbox.load(deployment), isNull);
        expect(exporter.calls, 0);
      } finally {
        reset.close();
        await worker.close();
      }
    },
  );

  test(
    'headless due completion preserves attempts without restart recovery',
    () async {
      await startLiveTask();
      expect(
        await runFinalArchiveWork(
          repository: repository,
          pairingStore: pairing,
          passphraseStore: passwords,
          client: coordinator().client,
          exporter: exporter,
          appVersion: '1.3.6',
          now: () => DateTime(2026, 12, 16),
        ),
        FinalArchiveState.received,
      );
      expect(await repository.events(type: EventType.taskAborted), isEmpty);
      expect(
        await repository.events(type: EventType.clockContextChanged),
        isEmpty,
      );
      expect(
        await repository.events(type: EventType.studyCompleted),
        hasLength(1),
      );
      expect((await repository.events()).first.id, 'live-task');
    },
  );

  test(
    'active enrollment without a final outbox can reset during collection',
    () async {
      final archive = coordinator(now: DateTime(2026, 12, 8, 8));
      final controller = AppController(
        repository: repository,
        sensingService: CountingSensingService(),
        now: clockAt('2026-12-08T08:00:00+05:30'),
        newId: sequentialIds(),
        appVersion: '1.3.6',
        finalArchive: archive,
      );
      await controller.initializeCore();
      final sensing = ResetFileLease.acquire(outbox.sensingLeasePath);
      try {
        expect(await outbox.load(deployment), isNull);
        await controller.archiveAndReset();
        expect(await repository.loadEnrollment(), isNull);
        expect(controller.enrollment, isNull);
      } finally {
        sensing.close();
        controller.dispose();
      }
    },
  );

  test(
    'requires completion event and closed day 15 before creating ciphertext',
    () async {
      expect(
        await coordinator().prepareIfComplete(),
        FinalArchiveState.notComplete,
      );
      await complete();
      expect(
        await coordinator(
          now: DateTime(2026, 12, 15, 23, 59),
        ).prepareIfComplete(),
        FinalArchiveState.notComplete,
      );
      expect(exporter.calls, 0);
      expect(await outbox.load(deployment), isNull);
    },
  );
  test(
    'one verified immutable archive survives manual-export overwrite and repeat prepare',
    () async {
      await complete();
      expect(
        await coordinator().prepareIfComplete(),
        FinalArchiveState.pending,
      );
      final first = (await outbox.load(deployment))!;
      final bytes = await first.file.readAsBytes();
      await File(exporter.lastPath!).writeAsString('overwritten manual export');
      expect(
        await coordinator().prepareIfComplete(),
        FinalArchiveState.pending,
      );
      expect(exporter.calls, 1);
      expect(await first.file.readAsBytes(), bytes);
      final verified = await StudyExportService(exportDirectory: directory)
          .verifyExport(
            first.file.path,
            password: 'synthetic-participant-passphrase',
          );
      expect(verified.manifest['deployment_id'], deployment);
    },
  );
  test(
    'missing passphrase and export failure preserve events and block reset',
    () async {
      await complete();
      await passwords.clear();
      expect(
        await coordinator().prepareIfComplete(),
        FinalArchiveState.needsAttention,
      );
      expect((await repository.events()).single.type, EventType.studyCompleted);
      await expectLater(
        repository.archiveAndReset(),
        throwsA(isA<PendingFinalArchiveException>()),
      );
      await passwords.saveForDeployment(
        deployment,
        'synthetic-participant-passphrase',
      );
      exporter.fail = true;
      expect(
        await coordinator().prepareIfComplete(),
        FinalArchiveState.needsAttention,
      );
      expect((await repository.events()).single.type, EventType.studyCompleted);
      exporter.fail = false;
      expect(
        await coordinator().prepareIfComplete(),
        FinalArchiveState.pending,
      );
    },
  );
  test(
    'storage failure leaves study records intact for later preparation',
    () async {
      await complete();
      await File(
        outbox.directory.path,
      ).writeAsString('no room for queue directory');
      expect(
        await coordinator().prepareIfComplete(),
        FinalArchiveState.needsAttention,
      );
      expect((await repository.events()).single.type, EventType.studyCompleted);
      await File(outbox.directory.path).delete();
      expect(
        await coordinator().prepareIfComplete(),
        FinalArchiveState.pending,
      );
    },
  );
  test(
    'offline restart retries same bytes and digest then retains acknowledged copy',
    () async {
      await complete();
      final sync = coordinator();
      await sync.prepareIfComplete();
      final first = (await outbox.load(deployment))!;
      final bytes = await first.file.readAsBytes();
      code = 503;
      expect(await sync.uploadPending(), FinalArchiveState.pending);
      await repository.close();
      repository = open();
      await repository.initialize();
      outbox = FinalArchiveOutbox.forDatabase('${directory.path}/study.db');
      code = 200;
      expect(await coordinator().uploadPending(), FinalArchiveState.received);
      final ack = (await outbox.load(deployment))!;
      expect(ack.sha256, first.sha256);
      expect(ack.receivedAt, DateTime.utc(2026, 12, 16, 8));
      expect(await ack.file.readAsBytes(), bytes);
      expect(bodies, [bytes, bytes]);
      expect((await repository.events()).length, 1);
      expect(exporter.calls, 1);
      await repository.archiveAndReset();
      expect(await ack.file.exists(), isTrue);
    },
  );
  test('wrong receipt or tampered queue cannot acknowledge or reset', () async {
    await complete();
    await coordinator().prepareIfComplete();
    wrongReceipt = true;
    expect(
      await coordinator().uploadPending(),
      FinalArchiveState.needsAttention,
    );
    await expectLater(
      repository.archiveAndReset(),
      throwsA(isA<PendingFinalArchiveException>()),
    );
    final item = (await outbox.load(deployment))!;
    expect(item.receivedAt, isNull);
    await item.file.writeAsString('tampered');
    wrongReceipt = false;
    expect(
      await coordinator().uploadPending(),
      FinalArchiveState.needsAttention,
    );
    expect(bodies.length, 1);
  });
  test('foreign pairing never exports or uploads local deployment', () async {
    await complete();
    await pairing.save(
      PairingState(
        endpoint: endpoint,
        deploymentId: 'foreign',
        token: 'synthetic-token',
      ),
    );
    expect(
      await coordinator().prepareIfComplete(),
      FinalArchiveState.needsAttention,
    );
    expect(exporter.calls, 0);
    expect(bodies, isEmpty);
  });
  test(
    'archive configuration stays disabled without synthetic opt-in and endpoint',
    () async {
      expect(createConfiguredFinalArchiveClient(), isNull);
      expect(
        createConfiguredFinalArchiveClient(
          endpoint: 'https://synthetic.example',
        ),
        isNull,
      );
      expect(
        createConfiguredFinalArchiveClient(syntheticEnabled: true),
        isNull,
      );
      await complete();
      final disabled = FinalArchiveCoordinator(
        repository: repository,
        outbox: outbox,
        pairingStore: pairing,
        passphraseStore: passwords,
        exporter: exporter,
        client: null,
      );
      expect(await disabled.prepareIfComplete(), FinalArchiveState.notEnabled);
      expect(await disabled.uploadPending(), FinalArchiveState.notEnabled);
      expect(await outbox.load(deployment), isNull);
      expect(bodies, isEmpty);
      expect(
        () => FinalArchiveClient(endpoint: Uri.parse('http://example.org')),
        throwsArgumentError,
      );
    },
  );
  test(
    'status-only completion never queues or uploads an archive; manual export remains available',
    () async {
      await complete();
      final client = createConfiguredFinalArchiveClient(
        mode: 'status-only',
        endpoint: endpoint.toString(),
        syntheticEnabled: true,
      );
      final disabled = FinalArchiveCoordinator(
        repository: repository,
        outbox: outbox,
        pairingStore: pairing,
        passphraseStore: passwords,
        exporter: exporter,
        client: client,
        now: () => DateTime(2026, 12, 17),
      );
      expect(await disabled.prepareIfComplete(), FinalArchiveState.notEnabled);
      expect(await disabled.uploadPending(), FinalArchiveState.notEnabled);
      expect(
        await runDailyStudyWork(
          repository: repository,
          pairingStore: pairing,
          passphraseStore: passwords,
          statusClient: createConfiguredStatusClient(
            endpoint: endpoint.toString(),
            syntheticEnabled: true,
          ),
          archiveClient: client,
          appVersion: '1.3.7',
          exporter: exporter,
          now: () => DateTime(2026, 12, 17),
        ),
        isTrue,
      );
      expect(statuses.single['phase'], 'complete');
      expect(await outbox.load(deployment), isNull);
      expect(exporter.calls, 0);
      expect(bodies, isEmpty);
      final manual = await exporter.createExport(
        await repository.snapshot(),
        password: 'synthetic-participant-passphrase',
      );
      final verified = await StudyExportService(
        exportDirectory: directory,
      ).verifyExport(manual, password: 'synthetic-participant-passphrase');
      expect(verified.manifest['deployment_id'], deployment);
      expect(await repository.loadEnrollment(), enrollment);
      expect(bodies, isEmpty);
    },
  );
  test(
    'foreground completion prepares upload and controller refuses pending reset',
    () async {
      code = 503;
      final controller = AppController(
        repository: repository,
        sensingService: CountingSensingService(),
        now: clockAt('2026-12-16T08:00:00+05:30'),
        newId: sequentialIds(),
        appVersion: '1.3.6',
        finalArchive: coordinator(),
      );
      await controller.initializeCore();
      await controller.onAppResumed();
      await controller.refreshFinalArchive();
      expect(controller.finalArchiveState, FinalArchiveState.pending);
      await expectLater(
        controller.archiveAndReset(),
        throwsA(isA<PendingFinalArchiveException>()),
      );
      expect(await repository.loadEnrollment(), isNotNull);
      controller.dispose();
    },
  );
  test(
    'reset and future enrollment cannot display a prior deployment receipt without resume',
    () async {
      await complete();
      final controller = AppController(
        repository: repository,
        sensingService: CountingSensingService(),
        now: clockAt('2026-12-16T08:00:00+05:30'),
        newId: sequentialIds(),
        appVersion: '1.3.6',
        finalArchive: coordinator(),
      );
      try {
        await controller.initializeCore();
        await controller.refreshFinalArchive();
        expect(controller.finalArchiveState, FinalArchiveState.received);
        final acknowledged = (await outbox.load(deployment))!;
        final originalBytes = await acknowledged.file.readAsBytes();
        expect(acknowledged.receivedAt, isNotNull);

        await controller.archiveAndReset();
        expect(controller.enrollment, isNull);
        expect(controller.finalArchiveState, FinalArchiveState.notComplete);
        await controller.enroll(
          participantId: 'DWIE-P002',
          labDate: DateTime(2027, 1, 8),
          protocolVersion: '1.4',
        );
        expect(controller.enrollment!.deploymentId, isNot(deployment));
        expect(controller.finalArchiveState, FinalArchiveState.notComplete);
        await controller.refreshPermissions();
        await controller.completeSetup();
        expect(controller.setupComplete, isTrue);
        expect(controller.finalArchiveState, FinalArchiveState.notComplete);
        expect(
          (await outbox.load(deployment))!.receivedAt,
          acknowledged.receivedAt,
        );
        expect(await acknowledged.file.readAsBytes(), originalBytes);
        expect(await outbox.load(controller.enrollment!.deploymentId), isNull);
        expect(bodies, hasLength(1));
      } finally {
        await controller.shutdown();
      }
    },
  );
  test(
    'worker closes day 15, uploads archive and leaves foreground database usable',
    () async {
      final worker = await openStatusWorkerRepository(
        factory: databaseFactoryFfi,
        file: File('${directory.path}/study.db'),
        key: key,
      );
      expect(
        await runFinalArchiveWork(
          repository: worker,
          pairingStore: pairing,
          passphraseStore: passwords,
          client: FinalArchiveClient(
            endpoint: endpoint,
            allowInsecureLocalhost: true,
          ),
          exporter: exporter,
          appVersion: '1.3.6',
          now: () => DateTime(2026, 12, 16),
        ),
        FinalArchiveState.received,
      );
      await worker.close();
      expect(
        (await repository.events()).any(
          (e) => e.type == EventType.studyCompleted,
        ),
        isTrue,
      );
      expect((await outbox.load(deployment))!.receivedAt, isNotNull);
    },
  );
  test(
    'interrupted queue copy recovers verified staging bytes without re-export',
    () async {
      await complete();
      await coordinator().prepareIfComplete();
      final first = (await outbox.load(deployment))!;
      final original = await first.file.readAsBytes();
      final lease = outbox.acquire();
      try {
        await outbox.write(
          PendingFinalArchive(
            deploymentId: deployment,
            endpoint: endpoint,
            file: first.file,
          ),
        );
        await first.file.delete();
      } finally {
        lease.close();
      }
      expect(
        await coordinator().prepareIfComplete(),
        FinalArchiveState.pending,
      );
      expect(exporter.calls, 1);
      expect(await first.file.readAsBytes(), original);
    },
  );
  test(
    'headless preparation defers while sensing owns its process lease',
    () async {
      final sensingLease = ResetFileLease.acquire(
        '${directory.path}/study.db.sensing.lock',
      );
      try {
        expect(
          await runFinalArchiveWork(
            repository: repository,
            pairingStore: pairing,
            passphraseStore: passwords,
            client: FinalArchiveClient(
              endpoint: endpoint,
              allowInsecureLocalhost: true,
            ),
            exporter: exporter,
            appVersion: '1.3.6',
            now: () => DateTime(2026, 12, 16),
          ),
          FinalArchiveState.pending,
        );
        expect(await outbox.load(deployment), isNull);
        expect(exporter.calls, 0);
      } finally {
        sensingLease.close();
      }
      // OS lease release (including process death) permits a later worker run.
      expect(
        await runFinalArchiveWork(
          repository: repository,
          pairingStore: pairing,
          passphraseStore: passwords,
          client: FinalArchiveClient(
            endpoint: endpoint,
            allowInsecureLocalhost: true,
          ),
          exporter: exporter,
          appVersion: '1.3.6',
          now: () => DateTime(2026, 12, 16),
        ),
        FinalArchiveState.received,
      );
      expect(exporter.calls, 1);
    },
  );
  test(
    'foreground archive includes the final sensing flush before export',
    () async {
      final controller = AppController(
        repository: repository,
        sensingService: _FlushSensingService(repository, enrollment),
        now: clockAt('2026-12-16T08:00:00+05:30'),
        newId: sequentialIds(),
        appVersion: '1.3.6',
        finalArchive: coordinator(),
      );
      await controller.initializeCore();
      await controller.onAppResumed();
      await controller.refreshFinalArchive();
      final item = (await outbox.load(deployment))!;
      final verified = await StudyExportService(exportDirectory: directory)
          .verifyExport(
            item.file.path,
            password: 'synthetic-participant-passphrase',
          );
      expect(
        verified.files.values.map(utf8.decode).join(),
        contains('final-sensing-flush'),
      );
      controller.dispose();
    },
  );
}

class _FlushSensingService extends CountingSensingService {
  _FlushSensingService(this.repository, this.enrollment);
  final EncryptedSqliteRepository repository;
  final Enrollment enrollment;
  @override
  Future<void> stop() async {
    // Model asynchronous native sensor shutdown delivering its last batch.
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await repository.append(
      StudyEvent.create(
        id: 'final-sensing-flush',
        enrollment: enrollment,
        type: EventType.screen,
        sourceTime: SourceTimestamp.fromDateTime(DateTime(2026, 12, 16)),
        appVersion: '1.3.6',
        payload: const {'state': 'locked'},
      ),
    );
  }
}

class _LiveSensing extends CountingSensingService {
  _LiveSensing(this.repository, this.enrollment, this.leasePath);
  final EncryptedSqliteRepository repository;
  final Enrollment enrollment;
  final String leasePath;
  final releaseWrite = Completer<void>();
  ResetFileLease? lease;
  Future<void>? pending;
  bool accepting = false;
  @override
  Future<void> start(Enrollment enrollment) async {
    lease ??= ResetFileLease.acquire(leasePath);
    accepting = true;
  }

  Future<void> acceptFinalMeasurement() => pending = (() async {
    if (!accepting) return;
    await releaseWrite.future;
    await repository.append(
      StudyEvent.create(
        id: 'accepted-before-closure',
        enrollment: enrollment,
        type: EventType.screen,
        sourceTime: SourceTimestamp.fromDateTime(
          DateTime(2026, 12, 15, 23, 59),
        ),
        appVersion: '1.3.6',
        payload: const {'state': 'locked'},
      ),
    );
  })();
  @override
  Future<void> stop() async {
    accepting = false;
    await pending;
    lease?.close();
    lease = null;
  }

  @override
  Future<void> dispose() => stop();
}

class CountingExporter implements StudyExporter {
  CountingExporter(this.delegate);
  final StudyExporter delegate;
  int calls = 0;
  bool fail = false;
  void Function()? beforeCreate;
  String? lastPath;
  @override
  Future<String> createExport(snapshot, {required String password}) async {
    calls++;
    beforeCreate?.call();
    if (fail) throw const FileSystemException('Synthetic full disk');
    return lastPath = await delegate.createExport(snapshot, password: password);
  }
}
