import 'dart:async';

import 'package:dwie_cams_app/app/app_bootstrap.dart';
import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/app/app_runtime.dart';
import 'package:dwie_cams_app/export/study_export_service.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/export_passphrase_store.dart';
import 'package:dwie_cams_app/storage/researcher_authenticator.dart';
import 'package:dwie_cams_app/storage/secure_key_store.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/ui/participant/task_preview_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_fixtures.dart';

void main() {
  testWidgets(
    'paints startup feedback before runtime initialization finishes',
    (WidgetTester tester) async {
      final completer = Completer<AppRuntime>();

      await tester.pumpWidget(AppBootstrap(loader: () => completer.future));

      expect(find.text('Preparing your study'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completer.complete(await _runtime());
      await tester.pump();

      expect(find.text('Your 15-day DWIE study'), findsOneWidget);
    },
  );

  testWidgets('preview entry point can inject UI test tools', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      AppBootstrap(
        loader: _runtime,
        taskPreviewBuilder: (controller) =>
            TaskPreviewScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Preview tasks'), findsOneWidget);
  });

  testWidgets('offers one fresh retry after initialization fails', (
    WidgetTester tester,
  ) async {
    var attempts = 0;

    Future<AppRuntime> loader() async {
      attempts += 1;
      if (attempts == 1) {
        throw StateError('database unavailable');
      }
      return _runtime();
    }

    await tester.pumpWidget(AppBootstrap(loader: loader));
    await tester.pumpAndSettle();

    expect(find.text('DWIE Study could not start'), findsOneWidget);
    expect(attempts, 1);

    await tester.tap(find.widgetWithText(FilledButton, 'Retry'));
    await tester.pump();
    await tester.pump();

    expect(attempts, 2);
    expect(find.text('Your 15-day DWIE study'), findsOneWidget);
  });

  testWidgets('shows a stable recovery code without exposing exception text', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      AppBootstrap(
        loader: () async => throw const DatabaseKeyUnavailableException(),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Recovery code: database_key_unavailable'),
      findsOneWidget,
    );
    expect(find.textContaining('Exception'), findsNothing);
  });

  testWidgets(
    'shows participant UI while background sensing is still starting',
    (WidgetTester tester) async {
      final pendingStart = Completer<void>();
      final sensing = CountingSensingService(startCompleter: pendingStart);
      final controller = await enrolledController(sensing: sensing);
      final keys = MemorySecureKeyStore();

      await tester.pumpWidget(
        AppBootstrap(
          loader: () => initializeAppRuntime(
            controller: controller,
            researcherAuthenticator: ResearcherAuthenticator(store: keys),
            exportPassphraseStore: MemoryExportPassphraseStore(),
            exportService: _NoopExporter(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Baseline · Day 1'), findsOneWidget);
      expect(sensing.startCalls, 1);
      expect(pendingStart.isCompleted, isFalse);

      pendingStart.complete();
      await tester.pump();
    },
  );
}

Future<AppRuntime> _runtime() async {
  final repository = MemoryStudyRepository();
  final controller = AppController(
    repository: repository,
    sensingService: FakeSensingService(),
    now: () => SourceTimestamp.parse('2026-12-01T09:00:00+05:30'),
    newId: () => 'event-1',
    appVersion: '1.1.0',
  );
  await controller.initialize();
  addTearDown(controller.dispose);
  final keys = MemorySecureKeyStore();
  return AppRuntime(
    controller: controller,
    researcherAuthenticator: ResearcherAuthenticator(store: keys),
    exportPassphraseStore: MemoryExportPassphraseStore(),
    exportService: _NoopExporter(),
  );
}

final class _NoopExporter implements StudyExporter {
  @override
  Future<String> createExport(
    RepositorySnapshot snapshot, {
    required String password,
  }) async => 'unused.dwie';
}
