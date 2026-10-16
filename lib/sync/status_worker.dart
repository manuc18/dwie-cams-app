import 'dart:io';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:workmanager/workmanager.dart';

import '../app/app_runtime.dart';
import '../storage/encrypted_sqlite_repository.dart';
import '../storage/secure_key_store.dart';
import 'pairing_store.dart';
import 'status_client.dart';
import 'status_sync_coordinator.dart';

const dailyStatusTask = 'dwie.status.daily.v1';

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
      final result = await runStatusWork(
        repository: repository,
        pairingStore: pairing,
        client: client,
      );
      // Only transient failure requests WorkManager backoff. Authentication or
      // contract failures retain the row for researcher action/next daily run.
      return result != SyncResult.pending;
    } on Object {
      return false;
    } finally {
      await repository?.close();
    }
  });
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
