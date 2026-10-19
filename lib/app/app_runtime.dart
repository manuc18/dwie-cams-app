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

/// Status-only releases require HTTPS. Synthetic opt-in is for loopback tests.
Uri? _configuredSyncEndpoint(String mode, String endpoint, bool synthetic) {
  final uri = Uri.tryParse(endpoint);
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  if (mode == 'status-only') return uri.scheme == 'https' ? uri : null;
  if (mode.isNotEmpty || !synthetic) return null;
  final local = {'localhost', '127.0.0.1', '::1'}.contains(uri.host);
  return local && (uri.scheme == 'http' || uri.scheme == 'https') ? uri : null;
}

/// No endpoint is enabled by default; credentials arrive only via pairing.
PairingClient? createConfiguredPairingClient({
  String mode = const String.fromEnvironment('DWIE_SYNC_MODE'),
  String endpoint = const String.fromEnvironment('DWIE_SYNC_ENDPOINT'),
  bool syntheticEnabled = const bool.fromEnvironment('DWIE_SYNTHETIC_SYNC'),
  PairingStore? store,
}) {
  final uri = _configuredSyncEndpoint(mode, endpoint, syntheticEnabled);
  if (uri == null) return null;
  return PairingClient(
    endpoint: uri,
    store: store ?? PairingStore(FlutterSecureKeyStore()),
    allowInsecureLocalhost: mode.isEmpty && syntheticEnabled,
  );
}

StatusClient? createConfiguredStatusClient({
  String mode = const String.fromEnvironment('DWIE_SYNC_MODE'),
  String endpoint = const String.fromEnvironment('DWIE_SYNC_ENDPOINT'),
  bool syntheticEnabled = const bool.fromEnvironment('DWIE_SYNTHETIC_SYNC'),
}) {
  final uri = _configuredSyncEndpoint(mode, endpoint, syntheticEnabled);
  if (uri == null) return null;
  return StatusClient(
    endpoint: uri,
    allowInsecureLocalhost: mode.isEmpty && syntheticEnabled,
  );
}

FinalArchiveClient? createConfiguredFinalArchiveClient({
  String mode = const String.fromEnvironment('DWIE_SYNC_MODE'),
  String endpoint = const String.fromEnvironment('DWIE_SYNC_ENDPOINT'),
  bool syntheticEnabled = const bool.fromEnvironment('DWIE_SYNTHETIC_SYNC'),
}) {
  if (mode.isNotEmpty) return null;
  final uri = _configuredSyncEndpoint(mode, endpoint, syntheticEnabled);
  if (uri == null) return null;
  return FinalArchiveClient(endpoint: uri, allowInsecureLocalhost: true);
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
