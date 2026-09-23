import 'dart:async';

import '../export/study_export_service.dart';
import '../storage/export_passphrase_store.dart';
import '../storage/researcher_authenticator.dart';
import 'app_controller.dart';

typedef AppRuntimeLoader = Future<AppRuntime> Function();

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
