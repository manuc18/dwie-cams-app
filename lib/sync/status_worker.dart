import 'dart:io';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:workmanager/workmanager.dart';
import 'package:uuid/uuid.dart';

import '../app/app_runtime.dart';
import '../storage/encrypted_sqlite_repository.dart';
import '../storage/secure_key_store.dart';
import 'pairing_store.dart';
import 'status_client.dart';
import 'status_sync_coordinator.dart';
import '../export/study_export_service.dart';
import '../storage/export_passphrase_store.dart';
import '../study/study_engine.dart';
import '../study/study_models.dart';
import 'final_archive_client.dart';
import 'final_archive_coordinator.dart';
import 'final_archive_outbox.dart';
import '../sensing/sensing_service.dart';
import '../study/study_schedule.dart';
import 'status_projector.dart';
import 'status_v1.dart';

const dailyStatusTask = 'dwie.status.daily.v1';

Future<bool> runDailyStudyWork({
  required EncryptedSqliteRepository repository,
  required PairingStore pairingStore,
  required ExportPassphraseStore passphraseStore,
  required StatusClient? statusClient,
  required FinalArchiveClient? archiveClient,
  required String appVersion,
  StudyExporter? exporter,
  DateTime Function()? now,
}) async {
  var retry = false;
  final clock = now ?? DateTime.now;
  try {
    if (statusClient != null) {
      await _queueHeadlessCompletion(
        repository,
        pairingStore,
        statusClient,
        appVersion,
        clock,
      );
    }
  } on Object {
    retry = true;
  }
  // Send the durable completion before expensive export. A worker terminated
  // during export must not repeatedly postpone this independent contact.
  var status = SyncResult.pending;
  try {
    status = await runStatusWork(
      repository: repository,
      pairingStore: pairingStore,
      client: statusClient,
    );
  } on Object {
    retry = true;
  }
  try {
    if (archiveClient != null) {
      final archive = await runFinalArchiveWork(
        repository: repository,
        pairingStore: pairingStore,
        passphraseStore: passphraseStore,
        client: archiveClient,
        appVersion: appVersion,
        exporter: exporter,
        now: clock,
      );
      retry = retry || archive == FinalArchiveState.pending;
    }
  } on Object {
    retry = true;
  }
  return !retry && status != SyncResult.pending;
}

Future<void> _queueHeadlessCompletion(
  EncryptedSqliteRepository repository,
  PairingStore pairingStore,
  StatusClient client,
  String appVersion,
  DateTime Function() now,
) async {
  final pairing = await pairingStore.load();
  if (pairing == null || pairing.endpoint != client.endpoint) return;
  final outbox = FinalArchiveOutbox.forDatabase(repository.databasePath);
  final reset = outbox.acquire();
  try {
    final snapshot = await repository.snapshot();
    if (snapshot.enrollment?.deploymentId != pairing.deploymentId ||
        snapshot.protocol == null ||
        StudySchedule(
              snapshot.enrollment!,
              snapshot.protocol!,
            ).phaseAt(now()) !=
            StudyPhase.complete) {
      return;
    }
    final sensing = outbox.acquireIdleSensing();
    try {
      final engine = StudyEngine(
        enrollment: snapshot.enrollment!,
        protocol: snapshot.protocol!,
        repository: repository,
        now: () => SourceTimestamp.fromDateTime(now()),
        newId: const Uuid().v4,
        appVersion: appVersion,
      );
      await engine.initializeForFinalArchive();
      final latest = await repository.latestStatus(pairing.deploymentId);
      final previous = latest == null
          ? null
          : jsonDecode(latest.payload) as Map<String, dynamic>;
      if (previous?['phase'] == 'complete') return;
      final completed = (await repository.events(
        type: EventType.studyCompleted,
      )).firstWhere((event) => event.deploymentId == pairing.deploymentId);
      final healthTime =
          previous == null ||
              (previous.containsKey('health_source_at') &&
                  previous['health_source_at'] == null)
          ? null
          : DateTime.parse(
              (previous['health_source_at'] ?? previous['source_at']) as String,
            );
      final collection = switch (previous?['collection_state']) {
        'collecting' => CollectionHealthState.collecting,
        'stopped' => CollectionHealthState.stopped,
        'attention_needed' => CollectionHealthState.attentionNeeded,
        _ => CollectionHealthState.notStarted,
      };
      final permissions = <PermissionKind, PermissionState>{};
      final previousPermissions =
          previous?['permission_health'] as Map<String, dynamic>?;
      for (final kind in PermissionKind.values) {
        final key = switch (kind) {
          PermissionKind.physicalActivity => 'physical_activity',
          PermissionKind.usageAccess => 'usage_access',
          PermissionKind.batteryOptimization => 'battery_optimization',
          _ => kind.name,
        };
        permissions[kind] = switch (previousPermissions?[key]) {
          'allowed' => PermissionState.allowed,
          'needs_setup' => PermissionState.needsSetup,
          _ => PermissionState.unavailable,
        };
      }
      await repository.queueStatus(pairing.deploymentId, (revision, current) {
        final projected = projectStatus(
          current,
          completed.sourceTime.wallClock,
          CollectionHealth(state: collection),
          permissions,
          revision,
          appVersion: appVersion,
        );
        return StatusV1(
          participantId: projected.participantId,
          deploymentId: projected.deploymentId,
          protocolVersion: projected.protocolVersion,
          appVersion: projected.appVersion,
          revision: revision,
          sourceAt: completed.sourceTime.utcTimestamp,
          healthSourceAt: healthTime,
          healthObservationUnavailable: healthTime == null,
          phase: projected.phase,
          studyDay: projected.studyDay,
          tasks: projected.tasks,
          collectionState: collection,
          permissionHealth: permissions,
        );
      });
    } finally {
      sensing.close();
    }
  } finally {
    reset.close();
  }
}

Future<void> registerDailyStatusWork() async {
  if (!Platform.isAndroid || createConfiguredStatusClient() == null) return;
  await Workmanager().initialize(statusCallbackDispatcher);
  await Workmanager().registerPeriodicTask(
    dailyStatusTask,
    dailyStatusTask,
    frequency: const Duration(days: 1),
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    backoffPolicy: BackoffPolicy.exponential,
    backoffPolicyDelay: const Duration(minutes: 15),
  );
}

@pragma('vm:entry-point')
void statusCallbackDispatcher() {
  Workmanager().executeTask((task, input) async {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    if (task != dailyStatusTask) return true;
    final client = createConfiguredStatusClient();
    if (client == null) return true;
    EncryptedSqliteRepository? repository;
    try {
      final store = FlutterSecureKeyStore();
      final pairing = PairingStore(store);
      if (await pairing.load() == null) return true;
      final documents = await getApplicationDocumentsDirectory();
      final file = File(path.join(documents.path, 'dwie-study.db'));
      // A worker never creates a new deployment or key, nor starts sensing.
      if (!await file.exists()) return true;
      final key = await store.readDatabaseKey();
      if (key == null) return false;
      repository = await openStatusWorkerRepository(
        factory: databaseFactory,
        file: file,
        key: key,
      );
      return await runDailyStudyWork(
        repository: repository,
        pairingStore: pairing,
        statusClient: client,
        passphraseStore: SecureExportPassphraseStore(store),
        archiveClient: createConfiguredFinalArchiveClient(),
        appVersion: await loadRuntimeAppVersion(),
      );
    } on Object {
      return false;
    } finally {
      await repository?.close();
    }
  });
}

/// A separate repository handle belongs to the headless runtime. Closing it
/// cannot invalidate the foreground handle; it never starts sensing or keys.
Future<FinalArchiveState> runFinalArchiveWork({
  required EncryptedSqliteRepository repository,
  required PairingStore pairingStore,
  required ExportPassphraseStore passphraseStore,
  required FinalArchiveClient? client,
  StudyExporter? exporter,
  required String appVersion,
  DateTime Function()? now,
}) async {
  if (client == null) return FinalArchiveState.notEnabled;
  final clock = now ?? DateTime.now;
  final archive = FinalArchiveCoordinator(
    repository: repository,
    outbox: FinalArchiveOutbox.forDatabase(repository.databasePath),
    pairingStore: pairingStore,
    passphraseStore: passphraseStore,
    exporter: exporter,
    client: client,
    now: clock,
    finalizeIfDue: (snapshot) async {
      final engine = StudyEngine(
        enrollment: snapshot.enrollment!,
        protocol: snapshot.protocol!,
        repository: repository,
        now: () => SourceTimestamp.fromDateTime(clock()),
        newId: const Uuid().v4,
        appVersion: appVersion,
      );
      await engine.initializeForFinalArchive();
    },
  );
  final result = await archive.prepareIfComplete();
  if (result != FinalArchiveState.pending) {
    return result;
  }
  final uploaded = await archive.uploadPending();
  // Sensing/reset contention can defer finalization before an intent exists.
  // Keep that due attempt pending so WorkManager retries after ownership clears.
  return uploaded == FinalArchiveState.notComplete
      ? FinalArchiveState.pending
      : uploaded;
}

Future<EncryptedSqliteRepository> openStatusWorkerRepository({
  required DatabaseFactory factory,
  required File file,
  required SecretKey key,
}) async {
  final repository = EncryptedSqliteRepository(
    databaseFactory: factory,
    databasePath: file.path,
    databaseKey: key,
    singleInstance: false,
  );
  await repository.initialize();
  return repository;
}

/// Contact with the last observed document, including after acknowledgment.
/// Preserve source time and health: this runtime makes no sensing observations.
Future<SyncResult> runStatusWork({
  required EncryptedSqliteRepository repository,
  required PairingStore pairingStore,
  required StatusClient? client,
}) async {
  if (client == null) return SyncResult.notEnabled;
  final pairing = await pairingStore.load();
  if (pairing == null) return SyncResult.notPaired;
  if (pairing.endpoint != client.endpoint ||
      (await repository.loadEnrollment())?.deploymentId !=
          pairing.deploymentId) {
    return SyncResult.needsAttention;
  }
  final latest = await repository.latestStatus(pairing.deploymentId);
  if (latest == null) return SyncResult.notPaired;
  try {
    final ack = await client.put(pairing, latest);
    return await repository.acknowledgeStatus(
          pairing.deploymentId,
          ack.revision,
          ack.receivedAt,
        )
        ? SyncResult.received
        : SyncResult.pending;
  } on StatusUploadException catch (error) {
    return error.retryable ? SyncResult.pending : SyncResult.needsAttention;
  }
}
