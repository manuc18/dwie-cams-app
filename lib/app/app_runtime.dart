import '../export/study_export_service.dart';
import '../storage/export_passphrase_store.dart';
import '../storage/researcher_authenticator.dart';
import 'app_controller.dart';

typedef AppRuntimeLoader = Future<AppRuntime> Function();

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
