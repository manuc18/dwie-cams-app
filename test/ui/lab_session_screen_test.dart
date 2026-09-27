import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/researcher_authenticator.dart';
import 'package:dwie_cams_app/study/lab_assessment.dart';
import 'package:dwie_cams_app/study/pss10_instrument.dart';
import 'package:dwie_cams_app/study/vas_f_instrument.dart';
import 'package:dwie_cams_app/ui/participant/lab_session_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_fixtures.dart';

void main() {
  testWidgets('requires the existing researcher PIN before pre assessments', (
    tester,
  ) async {
    final controller = await _labController();
    final authenticator = await _authenticator();
    await tester.pumpWidget(
      MaterialApp(
        home: LabSessionScreen(
          controller: controller,
          authenticator: authenticator,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Researcher PIN'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('lab-pin')), '000000');
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('PIN not recognized'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('lab-pin')), '123456');
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('PSS-10 · Before experiment'), findsOneWidget);
    expect(find.text('Researcher tools'), findsNothing);
  });

  testWidgets('backgrounding immediately relocks without ending the lab flow', (
    tester,
  ) async {
    final controller = await _labController();
    final authenticator = await _authenticator();
    await tester.pumpWidget(
      MaterialApp(
        home: LabSessionScreen(
          controller: controller,
          authenticator: authenticator,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('lab-pin')), '123456');
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('PSS-10 · Before experiment'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Researcher PIN'), findsOneWidget);
    expect(controller.labAssessment!.stage.name, 'prePss10');
  });

  testWidgets(
    'post VAS stays locked until pre assessments and experiment end',
    (tester) async {
      final controller = await _labController();
      await controller.startLabSession();
      await controller.submitLabPss10(
        Pss10Response(<int, int>{
          for (var item = 1; item <= 10; item++) item: 2,
        }),
      );
      await controller.submitLabVasF(
        VasFResponse(
          phase: LabAssessmentPhase.preExperiment,
          responses: <int, int>{
            for (var item = 1; item <= 18; item++) item: 50,
          },
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: LabSessionScreen(
            controller: controller,
            authenticator: await _authenticator(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('experiment is in progress'), findsOneWidget);
      expect(find.text('VAS-F · After experiment'), findsNothing);

      await tester.enterText(find.byKey(const Key('lab-pin')), '123456');
      await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
      await tester.pumpAndSettle();
      expect(find.text('VAS-F · After experiment'), findsOneWidget);
      expect(find.textContaining('PSS-10'), findsNothing);
    },
  );
}

Future<AppController> _labController() async {
  final controller = AppController(
    repository: await seededRepository(setupComplete: true),
    sensingService: FakeSensingService(),
    now: clockAt('2026-12-08T09:00:00+05:30'),
    newId: sequentialIds(),
    appVersion: '1.2.0',
  );
  await controller.initializeCore();
  return controller;
}

Future<ResearcherAuthentication> _authenticator() async =>
    _FakeResearcherAuthentication();

final class _FakeResearcherAuthentication implements ResearcherAuthentication {
  @override
  Future<bool> hasPin() async => true;

  @override
  Future<bool> authenticate(String pin) async => pin == '123456';
}
