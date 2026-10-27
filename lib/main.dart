import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import 'app/app_controller.dart';
import 'app/app_bootstrap.dart';
import 'app/app_runtime.dart';
import 'export/study_export_service.dart';
import 'notifications/ema_notification_service.dart';
import 'sensing/android_study_bridge.dart';
import 'sensing/cams_sensing_service.dart';
import 'storage/encrypted_sqlite_repository.dart';
import 'storage/export_passphrase_store.dart';
import 'storage/researcher_authenticator.dart';
import 'storage/secure_key_store.dart';
import 'study/study_models.dart';
import 'sync/pairing_store.dart';
import 'sync/status_sync_coordinator.dart';
import 'sync/status_worker.dart';
import 'sync/final_archive_coordinator.dart';
import 'sync/final_archive_outbox.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Restore independently of rendered frames: boot has no Activity/surface.
  Future<AppRuntime>? runtime;
  Future<AppRuntime> load() => runtime ??= buildAppRuntime().catchError((
    Object error,
    StackTrace stack,
  ) {
    runtime = null;
    Error.throwWithStackTrace(error, stack);
  });
  final startup = load();
  // UI handles errors; the headless service has a startup deadline.
  startup.ignore();
  runApp(AppBootstrap(loader: load));
}

Future<AppRuntime> buildAppRuntime() async {
  final appVersion = await loadRuntimeAppVersion();
  final secureKeys = FlutterSecureKeyStore();
  final documents = await getApplicationDocumentsDirectory();
  final databaseFile = File(path.join(documents.path, 'dwie-study.db'));
  final repository = EncryptedSqliteRepository(
    databaseFactory: databaseFactory,
    databasePath: databaseFile.path,
    databaseKey: await loadDatabaseKeyFor(
      database: databaseFile,
      store: secureKeys,
    ),
  );
  const ids = Uuid();
  final bridge = AndroidStudyBridge();
  final sensing = CamsSensingService(
    repository: repository,
    androidBridge: bridge,
    appVersion: appVersion,
    newId: ids.v4,
    sensingLeasePath: '${databaseFile.path}.sensing.lock',
  );
  final controller = AppController(
    repository: repository,
    sensingService: sensing,
    now: () => SourceTimestamp.fromDateTime(DateTime.now()),
    newId: ids.v4,
    appVersion: appVersion,
    notificationService: EmaNotificationService(
      backend: FlutterStudyNotificationBackend(),
    ),
  );
  controller.statusSync = StatusSyncCoordinator(
    repository: repository,
    outbox: repository,
    pairingStore: PairingStore(secureKeys),
    client: createConfiguredStatusClient(),
    appVersion: appVersion,
    health: () => controller.collectionHealth,
    permissions: () => controller.permissions,
  );
  final passphrases = SecureExportPassphraseStore(secureKeys);
  // Status-only configuration retains local export and completion leases.
  controller.finalArchive = FinalArchiveCoordinator(
    repository: repository,
    outbox: FinalArchiveOutbox.forDatabase(databaseFile.path),
    pairingStore: PairingStore(secureKeys),
    passphraseStore: passphrases,
    client: createConfiguredFinalArchiveClient(),
  );
  try {
    await registerDailyStatusWork();
  } on Object {
    // A scheduler failure must not prevent local collection or enrollment.
    controller.syncResult = SyncResult.needsAttention;
  }
  return initializeAppRuntime(
    controller: controller,
    researcherAuthenticator: ResearcherAuthenticator(store: secureKeys),
    exportPassphraseStore: passphrases,
    exportService: StudyExportService(
      exportDirectory: Directory(path.join(documents.path, 'exports')),
    ),
  );
}
