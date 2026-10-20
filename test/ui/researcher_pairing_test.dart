import 'package:dwie_cams_app/export/study_export_service.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/export_passphrase_store.dart';
import 'package:dwie_cams_app/storage/researcher_authenticator.dart';
import 'package:dwie_cams_app/storage/secure_key_store.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/sync/pairing_client.dart';
import 'package:dwie_cams_app/sync/pairing_store.dart';
import 'package:dwie_cams_app/ui/researcher/researcher_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_fixtures.dart';

void main() {
  testWidgets(
    'live pairing guidance does not describe the build as synthetic',
    (tester) async {
      final controller = await enrolledController(
        sensing: FakeSensingService(),
      );
      await controller.initialize();
      addTearDown(controller.shutdown);
      await tester.pumpWidget(
        MaterialApp(
          home: ResearcherScreen(
            controller: controller,
            authenticator: ResearcherAuthenticator(
              store: MemorySecureKeyStore(),
            ),
            exportPassphraseStore: MemoryExportPassphraseStore(),
            exportService: _Exporter(),
            pairingClient: PairingClient(
              endpoint: Uri.parse('https://dwie-research-dashboard.vercel.app'),
              store: PairingStore(MemorySecureKeyStore()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Pair or re-pair phone'), 300);
      await tester.pumpAndSettle();
      expect(find.textContaining('Synthetic testing only'), findsNothing);
      expect(find.textContaining('Verify the participant ID'), findsOneWidget);
      expect(
        find.textContaining('confirm the dashboard deployment ID'),
        findsOneWidget,
      );
      controller.dispose();
    },
  );

  testWidgets(
    'supervised pairing saves credentials without changing enrollment or events',
    (tester) async {
      final controller = await enrolledController(
        sensing: FakeSensingService(),
      );
      await controller.initialize();
      addTearDown(controller.shutdown);
      final before = await controller.repositorySnapshot();
      final client = _PairingClient(PairingStore(MemorySecureKeyStore()));
      await tester.pumpWidget(
        MaterialApp(
          home: ResearcherScreen(
            controller: controller,
            authenticator: ResearcherAuthenticator(
              store: MemorySecureKeyStore(),
            ),
            exportPassphraseStore: MemoryExportPassphraseStore(),
            exportService: _Exporter(),
            pairingClient: client,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Pair or re-pair phone'), 300);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pair or re-pair phone'));
      await tester.pumpAndSettle();
      expect(find.textContaining('DWIE-P001'), findsWidgets);
      expect(find.textContaining('8 Dec 2026'), findsWidgets);
      await tester.enterText(
        find.byKey(const Key('pairing-code')),
        'synthetic-code',
      );
      await tester.tap(find.text('Save pairing'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Pairing saved on this phone'),
        findsOneWidget,
      );
      expect(
        (await client.store.load())!.deploymentId,
        activeEnrollment.deploymentId,
      );
      final after = await controller.repositorySnapshot();
      expect(after.enrollment, before.enrollment);
      expect(after.events, before.events);
      expect(find.textContaining('opaque-secret-token'), findsNothing);
      controller.dispose();
    },
  );

  testWidgets('pairing errors are actionable and the code can be retried', (
    tester,
  ) async {
    final controller = await enrolledController(sensing: FakeSensingService());
    await controller.initialize();
    addTearDown(controller.shutdown);
    final client = _PairingClient(PairingStore(MemorySecureKeyStore()))
      ..reject = true;
    await tester.pumpWidget(
      MaterialApp(
        home: ResearcherScreen(
          controller: controller,
          authenticator: ResearcherAuthenticator(store: MemorySecureKeyStore()),
          exportPassphraseStore: MemoryExportPassphraseStore(),
          exportService: _Exporter(),
          pairingClient: client,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Pair or re-pair phone'), 300);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pair or re-pair phone'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pairing-code')), 'expired');
    await tester.tap(find.text('Save pairing'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Request a fresh code'), findsOneWidget);
    expect(await client.store.load(), isNull);
    client.reject = false;
    await tester.enterText(
      find.byKey(const Key('pairing-code')),
      'replacement',
    );
    await tester.tap(find.text('Save pairing'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Pairing saved on this phone'), findsOneWidget);
    controller.dispose();
  });
}

class _PairingClient extends PairingClient {
  _PairingClient(PairingStore store)
    : super(endpoint: Uri.parse('https://synthetic.example'), store: store);
  bool reject = false;
  @override
  Future<PairingState> pair({
    required String code,
    required Enrollment enrollment,
  }) async {
    if (reject) {
      throw const PairingException(
        'Request a fresh code from the researcher dashboard.',
      );
    }
    final state = PairingState(
      endpoint: endpoint,
      deploymentId: enrollment.deploymentId,
      token: 'opaque-secret-token',
    );
    await store.save(state);
    return state;
  }
}

class _Exporter implements StudyExporter {
  @override
  Future<String> createExport(
    RepositorySnapshot snapshot, {
    required String password,
  }) async => 'unused';
}
