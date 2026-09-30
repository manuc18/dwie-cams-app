import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/study/lab_assessment.dart';
import 'package:dwie_cams_app/study/pss10_instrument.dart';
import 'package:dwie_cams_app/ui/participant/pss10_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_fixtures.dart';

void main() {
  testWidgets('shows two PSS items, requires answers, and restores its draft', (
    tester,
  ) async {
    final controller = await _prePssController();
    await tester.pumpWidget(
      MaterialApp(home: Pss10Screen(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Question 1 of 10'), findsOneWidget);
    expect(find.text('Question 2 of 10'), findsOneWidget);
    expect(find.text('Question 3 of 10'), findsNothing);
    expect(find.text('0  Never'), findsNWidgets(2));
    expect(find.text('4  Very Often'), findsNWidgets(2));
    expect(find.byKey(const Key('pss-bottom-navigation')), findsOneWidget);
    final next = find.widgetWithText(FilledButton, 'Continue');
    expect(tester.widget<FilledButton>(next).onPressed, isNull);

    final firstSlider = find.descendant(
      of: find.byKey(const Key('pss-response-1')),
      matching: find.byKey(const Key('response-slider')),
    );
    final firstRect = tester.getRect(firstSlider);
    await tester.tapAt(firstRect.center);
    await tester.pump();
    final secondSlider = find.descendant(
      of: find.byKey(const Key('pss-response-2')),
      matching: find.byKey(const Key('response-slider')),
    );
    final secondRect = tester.getRect(secondSlider);
    await tester.tapAt(Offset(secondRect.center.dx + 40, secondRect.center.dy));
    await tester.pump();
    expect(tester.widget<FilledButton>(next).onPressed, isNotNull);
    expect(
      controller.latestLabQuestionnaireDraft(
        instrument: Pss10Instrument.instrumentVersion,
        phase: LabAssessmentPhase.preExperiment,
      ),
      containsPair(1, 2),
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(home: Pss10Screen(controller: controller)),
    );
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const Key('pss-response-1')),
        matching: find.byKey(const Key('selected-response-slider')),
      ),
      findsOneWidget,
    );
  });
}

Future<AppController> _prePssController() async {
  final controller = AppController(
    repository: await seededRepository(setupComplete: true),
    sensingService: FakeSensingService(),
    now: clockAt('2026-12-08T09:00:00+05:30'),
    newId: sequentialIds(),
    appVersion: '1.2.0',
  );
  await controller.initializeCore();
  await controller.startLabSession();
  return controller;
}
