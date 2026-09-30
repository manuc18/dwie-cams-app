import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/study/lab_assessment.dart';
import 'package:dwie_cams_app/study/pss10_instrument.dart';
import 'package:dwie_cams_app/study/vas_f_instrument.dart';
import 'package:dwie_cams_app/ui/participant/vas_f_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_fixtures.dart';

void main() {
  testWidgets('shows two VAS items with no default or interior labels', (
    tester,
  ) async {
    final controller = await _preVasController();
    await tester.pumpWidget(
      MaterialApp(
        home: VasFScreen(
          controller: controller,
          phase: LabAssessmentPhase.preExperiment,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Item 1 of 18'), findsOneWidget);
    expect(find.text('Item 2 of 18'), findsOneWidget);
    expect(find.byKey(const Key('vas-marker-1')), findsNothing);
    expect(find.text('50'), findsNothing);
    expect(find.byKey(const Key('vas-bottom-navigation')), findsOneWidget);
    final next = find.widgetWithText(FilledButton, 'Continue');
    expect(tester.widget<FilledButton>(next).onPressed, isNull);

    await tester.tap(find.byKey(const Key('vas-control-1')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('vas-control-2')));
    await tester.pump();
    expect(find.byKey(const Key('vas-marker-1')), findsOneWidget);
    expect(tester.widget<FilledButton>(next).onPressed, isNotNull);
    final draft = controller.latestLabQuestionnaireDraft(
      instrument: VasFInstrument.instrumentVersion,
      phase: LabAssessmentPhase.preExperiment,
    );
    expect(draft[1], inInclusiveRange(0, 100));
  });
}

Future<AppController> _preVasController() async {
  final controller = AppController(
    repository: await seededRepository(setupComplete: true),
    sensingService: FakeSensingService(),
    now: clockAt('2026-12-08T09:00:00+05:30'),
    newId: sequentialIds(),
    appVersion: '1.2.0',
  );
  await controller.initializeCore();
  await controller.startLabSession();
  await controller.submitLabPss10(
    Pss10Response(<int, int>{for (var item = 1; item <= 10; item++) item: 2}),
  );
  return controller;
}
