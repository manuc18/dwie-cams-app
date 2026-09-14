import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import 'app/app_controller.dart';
import 'app/dwie_app.dart';
import 'export/study_export_service.dart';
import 'notifications/ema_notification_service.dart';
import 'sensing/android_study_bridge.dart';
import 'sensing/cams_sensing_service.dart';
import 'storage/encrypted_sqlite_repository.dart';
import 'storage/export_passphrase_store.dart';
import 'storage/researcher_authenticator.dart';
import 'storage/secure_key_store.dart';
import 'study/study_models.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final secureKeys = FlutterSecureKeyStore();
  final documents = await getApplicationDocumentsDirectory();
  final repository = EncryptedSqliteRepository(
    databaseFactory: databaseFactory,
    databasePath: path.join(documents.path, 'dwie-study.db'),
    databaseKey: await secureKeys.loadOrCreateDatabaseKey(),
  );
  const ids = Uuid();
  final bridge = AndroidStudyBridge();
  final sensing = CamsSensingService(
    repository: repository,
    androidBridge: bridge,
    appVersion: '1.0.0',
    newId: ids.v4,
  );
  final controller = AppController(
    repository: repository,
    sensingService: sensing,
    now: () => SourceTimestamp.fromDateTime(DateTime.now()),
    newId: ids.v4,
    appVersion: '1.0.0',
    notificationService: EmaNotificationService(
      backend: FlutterStudyNotificationBackend(),
    ),
  );
  await controller.initialize();
  runApp(
    DwieApp(
      controller: controller,
      researcherAuthenticator: ResearcherAuthenticator(store: secureKeys),
      exportPassphraseStore: SecureExportPassphraseStore(secureKeys),
      exportService: StudyExportService(
        exportDirectory: Directory(path.join(documents.path, 'exports')),
      ),
    ),
  );
}
