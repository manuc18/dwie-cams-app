import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/app/theme.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/ui/participant/cbi_s_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_fixtures.dart';

void main() {
  testWidgets(
    'shows three unselected items, requires all, autosaves, and supports Back',
    (tester) async {
      final controller = await _cbiController();
      await _pumpScreen(tester, controller, startAttempt: false);

      expect(find.text('Questions 1–3 of 25'), findsOneWidget);
      expect(find.text('Questions 4–6 of 25'), findsNothing);
      expect(find.byKey(const Key('response-slider')), findsNWidgets(3));
      expect(find.text('Move the slider to choose 1–5'), findsNWidgets(3));
      expect(
        find.byKey(const Key('unselected-response-slider')),
        findsNWidgets(3),
      );

      final next = find.widgetWithText(FilledButton, 'Continue');
      expect(tester.widget<FilledButton>(next).onPressed, isNull);
      await _answer(tester, 0, 2);
      await tester.pump();
      expect(tester.widget<FilledButton>(next).onPressed, isNull);
      await _answer(tester, 1, 4);
      await tester.pump();
      expect(tester.widget<FilledButton>(next).onPressed, isNull);
      await _answer(tester, 2, 5);
      await tester.pump();
      expect(tester.widget<FilledButton>(next).onPressed, isNotNull);
      expect(controller.latestCbiSDraft(), containsPair(1, 2));
      expect(controller.latestCbiSDraft(), containsPair(2, 4));
      expect(controller.latestCbiSDraft(), containsPair(3, 5));

      await tester.tap(next);
      await tester.pump();
      expect(find.text('Questions 4–6 of 25'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Back'));
      await tester.pump();
      expect(find.text('Questions 1–3 of 25'), findsOneWidget);
    },
  );

  testWidgets('restores the page containing the first incomplete item', (
    tester,
  ) async {
    final controller = await _cbiController();
    await controller.saveCbiSDraft(const <int, int>{1: 2, 2: 3, 3: 4});

    await _pumpScreen(tester, controller, startAttempt: false);

    expect(find.text('Questions 4–6 of 25'), findsOneWidget);
    expect(find.text('Move the slider to choose 1–5'), findsWidgets);
    await tester.scrollUntilVisible(
      find.byKey(const Key('cbi-response-6')),
      120,
    );
    expect(find.byKey(const Key('cbi-response-6')), findsOneWidget);
  });

  testWidgets('uses nine pages and leaves item 25 alone', (tester) async {
    final controller = await _cbiController();
    await controller.saveCbiSDraft(<int, int>{
      for (var item = 1; item < 25; item++) item: 3,
    });

    await _pumpScreen(tester, controller, startAttempt: false);

    expect(find.text('Question 25 of 25'), findsOneWidget);
    expect(find.byKey(const Key('response-slider')), findsOneWidget);
    expect(find.text('Move the slider to choose 1–5'), findsOneWidget);
  });

  testWidgets('reviews every answer and returns to the selected item page', (
    tester,
  ) async {
    final controller = await _cbiController();
    await controller.saveCbiSDraft(<int, int>{
      for (var item = 1; item <= 25; item++) item: 4,
    });

    await _pumpScreen(tester, controller);

    expect(find.text('Review your answers'), findsOneWidget);
    expect(find.byKey(const Key('cbi-review-item-1')), findsOneWidget);
    expect(find.byKey(const Key('cbi-review-item-25')), findsOneWidget);
    expect(find.text('Answered'), findsNWidgets(25));
    final submit = find.widgetWithText(FilledButton, 'Submit CBI-S');
    expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);

    await tester.scrollUntilVisible(
      find.byKey(const Key('cbi-review-item-14')),
      300,
    );
    await tester.tap(find.byKey(const Key('cbi-review-item-14')));
    await tester.pump();
    expect(find.text('Questions 13–15 of 25'), findsOneWidget);
    expect(find.text('Studies · Colleagues'), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, 'Return to review'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Return to review'));
    await tester.pump();
    expect(find.text('Review your answers'), findsOneWidget);
  });

  testWidgets(
    'numbers questions and keeps navigation fixed below the scroll area',
    (tester) async {
      final controller = await _cbiController();
      await _pumpScreen(tester, controller, startAttempt: false);

      expect(find.text('1. How often do you feel tired?'), findsOneWidget);
      expect(find.text('Personal exhaustion'), findsOneWidget);
      expect(find.byKey(const Key('cbi-bottom-navigation')), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Back'), findsOneWidget);
    },
  );
}

Future<AppController> _cbiController() async {
  final controller = AppController(
    repository: await seededRepository(setupComplete: true),
    sensingService: FakeSensingService(),
    now: clockAt('2026-12-08T19:00:00+05:30'),
    newId: sequentialIds(),
    appVersion: '1.2.0',
  );
  await controller.initializeCore();
  return controller;
}

Future<void> _pumpScreen(
  WidgetTester tester,
  AppController controller, {
  bool startAttempt = true,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: DwieTheme.light,
      home: CbiSScreen(controller: controller, startAttempt: startAttempt),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _answer(WidgetTester tester, int index, int value) async {
  final slider = find.byKey(const Key('response-slider')).at(index);
  await tester.ensureVisible(slider);
  final rect = tester.getRect(slider);
  final fraction = (value - 1) / 4;
  await tester.tapAt(
    Offset(rect.left + 14 + (rect.width - 28) * fraction, rect.center.dy),
  );
}
