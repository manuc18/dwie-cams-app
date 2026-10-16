import 'dart:io';

import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/app/dwie_app.dart';
import 'package:dwie_cams_app/export/study_export_service.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/researcher_authenticator.dart';
import 'package:dwie_cams_app/storage/export_passphrase_store.dart';
import 'package:dwie_cams_app/storage/secure_key_store.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/ui/researcher/researcher_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('sets PIN and validates export and reset confirmations', (
    WidgetTester tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('dwie-ui-export-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final repository = MemoryStudyRepository();
    await repository.initialize();
    final enrollment = Enrollment(
      participantId: 'DWIE-P001',
      labDate: DateTime(2026, 12, 8),
      protocolVersion: '1.0',
      deploymentId: 'deployment-1',
      enrolledAt: DateTime.utc(2026, 12, 1, 3, 30),
    );
    await repository.saveEnrollment(
      enrollment,
      const StudyProtocolConfig.phase1(),
    );
    await repository.append(
      StudyEvent.create(
        id: 'setup',
        enrollment: enrollment,
        type: EventType.setupCompleted,
        sourceTime: SourceTimestamp.parse('2026-12-01T07:00:00+05:30'),
        appVersion: '1.0.0',
        payload: const <String, Object?>{},
      ),
    );
    var id = 0;
    final controller = AppController(
      repository: repository,
      sensingService: FakeSensingService(),
      now: () => SourceTimestamp.parse('2026-12-01T09:00:00+05:30'),
      newId: () => 'event-${id++}',
      appVersion: '1.0.0',
    );
    await controller.initialize();
    final authenticator = ResearcherAuthenticator(
      store: MemorySecureKeyStore(),
      randomBytes: (int count) => List<int>.filled(count, 3),
    );
    final passphraseStore = MemoryExportPassphraseStore();
    String? sharedExportPath;
    final exporter = _FakeStudyExporter(directory);

    await tester.pumpWidget(
      DwieApp(
        controller: controller,
        researcherAuthenticator: authenticator,
        exportPassphraseStore: passphraseStore,
        exportService: StudyExportService(exportDirectory: directory),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Help'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Researcher access'), 200);
    await tester.tap(find.text('Researcher access'));
    await tester.pumpAndSettle();

    expect(find.text('Set researcher PIN'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: ResearcherScreen(
          controller: controller,
          authenticator: authenticator,
          exportPassphraseStore: passphraseStore,
          exportService: exporter,
          shareExport: (String path) async => sharedExportPath = path,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Researcher tools'), findsOneWidget);
    expect(find.text('DWIE-P001'), findsWidgets);
    expect(find.text('deployment-1'), findsOneWidget);

    final exportButton = find.widgetWithText(
      FilledButton,
      'Create encrypted export',
    );
    await tester.ensureVisible(exportButton);
    await tester.pumpAndSettle();
    final exportAction = tester.widget<FilledButton>(exportButton).onPressed;
    expect(exportAction, isNotNull);
    exportAction!();
    await tester.pumpAndSettle();
    expect(find.text('Set study export passphrase'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('export-password')),
      'first password',
    );
    await tester.enterText(
      find.byKey(const Key('confirm-export-password')),
      'second password',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save passphrase'));
    await tester.pump();
    expect(find.text('Passwords do not match'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('export-password')),
      'correct horse battery staple',
    );
    await tester.enterText(
      find.byKey(const Key('confirm-export-password')),
      'correct horse battery staple',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save passphrase'));
    await tester.pumpAndSettle();

    expect(
      await passphraseStore.loadForDeployment(enrollment.deploymentId),
      'correct horse battery staple',
    );
    expect(find.text('Study export passphrase configured'), findsOneWidget);

    await tester.ensureVisible(exportButton);
    await tester.pumpAndSettle();
    final configuredExportAction = tester
        .widget<FilledButton>(exportButton)
        .onPressed;
    expect(configuredExportAction, isNotNull);
    await tester.runAsync(() async {
      configuredExportAction!();
      for (
        var attempt = 0;
        attempt < 400 && sharedExportPath == null;
        attempt++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('export-password')), findsNothing);
    expect(sharedExportPath, isNotNull);
    expect(File(sharedExportPath!).existsSync(), isTrue);
    expect(exporter.password, 'correct horse battery staple');

    await tester.tap(find.text('Archive and reset'));
    await tester.pumpAndSettle();
    expect(find.textContaining('DWIE-P001'), findsWidgets);
    expect(find.textContaining('deployment-1'), findsWidgets);
    expect(find.byKey(const Key('reset-participant-id')), findsOneWidget);
    controller.dispose();
  });
}

final class _FakeStudyExporter implements StudyExporter {
  _FakeStudyExporter(this.directory);

  final Directory directory;
  String? password;

  @override
  Future<String> createExport(
    RepositorySnapshot snapshot, {
    required String password,
  }) async {
    this.password = password;
    final file = File('${directory.path}/DWIE_P001_test.dwie');
    await file.writeAsString('encrypted fixture');
    return file.path;
  }
}
