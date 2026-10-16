import 'dart:async';
import 'package:package_info_plus/package_info_plus.dart';

import '../export/study_export_service.dart';
import '../storage/export_passphrase_store.dart';
import '../storage/researcher_authenticator.dart';
import '../storage/secure_key_store.dart';
import '../sync/pairing_client.dart';
import '../sync/pairing_store.dart';
import '../sync/status_client.dart';
import '../sync/final_archive_client.dart';
import 'app_controller.dart';

typedef AppRuntimeLoader = Future<AppRuntime> Function();

Future<String> loadRuntimeAppVersion() async =>
    (await PackageInfo.fromPlatform()).version;

/// No endpoint is enabled by default; credentials arrive only via pairing.
/// Until institutional release
/// approval, configuration is explicitly restricted to synthetic builds.
PairingClient? createConfiguredPairingClient({
  String endpoint = const String.fromEnvironment('DWIE_SYNC_ENDPOINT'),
  bool syntheticEnabled = const bool.fromEnvironment('DWIE_SYNTHETIC_SYNC'),
  PairingStore? store,
}) {
  if (!syntheticEnabled || endpoint.isEmpty) return null;
  return PairingClient(
    endpoint: Uri.parse(endpoint),
    store: store ?? PairingStore(FlutterSecureKeyStore()),
    allowInsecureLocalhost: syntheticEnabled,
  );
}

StatusClient? createConfiguredStatusClient({
  String endpoint = const String.fromEnvironment('DWIE_SYNC_ENDPOINT'),
  bool syntheticEnabled = const bool.fromEnvironment('DWIE_SYNTHETIC_SYNC'),
}) {
  if (!syntheticEnabled || endpoint.isEmpty) return null;
  return StatusClient(
    endpoint: Uri.parse(endpoint),
    allowInsecureLocalhost: true,
  );
}

FinalArchiveClient? createConfiguredFinalArchiveClient({
  String endpoint = const String.fromEnvironment('DWIE_SYNC_ENDPOINT'),
  bool syntheticEnabled = const bool.fromEnvironment('DWIE_SYNTHETIC_SYNC'),
}) {
  if (!syntheticEnabled || endpoint.isEmpty) return null;
  return FinalArchiveClient(
    endpoint: Uri.parse(endpoint),
    allowInsecureLocalhost: true,
  );
}

Future<AppRuntime> initializeAppRuntime({
  required AppController controller,
  required ResearcherAuthenticator researcherAuthenticator,
  required ExportPassphraseStore exportPassphraseStore,
  required StudyExporter exportService,
}) async {
  await controller.initializeCore();
  final runtime = AppRuntime(
    controller: controller,
    researcherAuthenticator: researcherAuthenticator,
    exportPassphraseStore: exportPassphraseStore,
    exportService: exportService,
  );
  unawaited(controller.initializeBackgroundServices());
  return runtime;
}

final class AppRuntime {
  const AppRuntime({
    required this.controller,
    required this.researcherAuthenticator,
    required this.exportPassphraseStore,
    required this.exportService,
  });

  final AppController controller;
  final ResearcherAuthenticator researcherAuthenticator;
  final ExportPassphraseStore exportPassphraseStore;
  final StudyExporter exportService;

  Future<void> shutdown() => controller.shutdown();
}
