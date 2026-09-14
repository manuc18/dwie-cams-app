import 'package:flutter/material.dart';

import '../export/study_export_service.dart';
import '../storage/researcher_authenticator.dart';
import '../storage/export_passphrase_store.dart';
import '../ui/onboarding/onboarding_screen.dart';
import '../ui/participant/participant_home_screen.dart';
import '../ui/setup/permission_setup_screen.dart';
import 'app_controller.dart';
import 'theme.dart';

final class DwieApp extends StatelessWidget {
  const DwieApp({
    required this.controller,
    this.researcherAuthenticator,
    this.exportPassphraseStore,
    this.exportService,
    super.key,
  });

  final AppController controller;
  final ResearcherAuthenticator? researcherAuthenticator;
  final ExportPassphraseStore? exportPassphraseStore;
  final StudyExporter? exportService;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'DWIE Study',
    theme: DwieTheme.light,
    home: AnimatedBuilder(
      animation: controller,
      builder: (BuildContext context, Widget? child) {
        if (!controller.isInitialized) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (controller.enrollment == null) {
          return OnboardingScreen(controller: controller);
        }
        if (!controller.setupComplete) {
          return PermissionSetupScreen(controller: controller);
        }
        return ParticipantHomeScreen(
          controller: controller,
          researcherAuthenticator: researcherAuthenticator,
          exportPassphraseStore: exportPassphraseStore,
          exportService: exportService,
        );
      },
    ),
  );
}
