import 'package:flutter/material.dart';

import '../export/study_export_service.dart';
import '../storage/researcher_authenticator.dart';
import '../storage/export_passphrase_store.dart';
import '../ui/onboarding/onboarding_screen.dart';
import '../ui/participant/participant_home_screen.dart';
import '../ui/setup/permission_setup_screen.dart';
import 'app_controller.dart';
import 'theme.dart';

typedef TaskPreviewBuilder = Widget Function(AppController controller);

final class DwieApp extends StatelessWidget {
  const DwieApp({
    required this.controller,
    this.researcherAuthenticator,
    this.exportPassphraseStore,
    this.exportService,
    this.taskPreviewBuilder,
    super.key,
  });

  final AppController controller;
  final ResearcherAuthenticator? researcherAuthenticator;
  final ExportPassphraseStore? exportPassphraseStore;
  final StudyExporter? exportService;
  final TaskPreviewBuilder? taskPreviewBuilder;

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
          return OnboardingScreen(
            controller: controller,
            onTaskPreview: taskPreviewBuilder == null
                ? null
                : () => Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => taskPreviewBuilder!(controller),
                    ),
                  ),
          );
        }
        if (!controller.setupComplete) {
          return PermissionSetupScreen(controller: controller);
        }
        return ParticipantHomeScreen(
          controller: controller,
          researcherAuthenticator: researcherAuthenticator,
          exportPassphraseStore: exportPassphraseStore,
          exportService: exportService,
          taskPreviewBuilder: taskPreviewBuilder == null
              ? null
              : (_) => taskPreviewBuilder!(controller),
        );
      },
    ),
  );
}
