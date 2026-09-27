import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/ui/participant/cbi_s_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_fixtures.dart';

void main() {
  testWidgets(
    'shows two unselected items, requires both, autosaves, and supports Back',
    (tester) async {
      final controller = await _cbiController();
      await _pumpScreen(tester, controller, startAttempt: false);

      expect(find.text('Questions 1–2 of 25'), findsOneWidget);
      expect(find.text('Questions 3–4 of 25'), findsNothing);
      expect(find.byType(Slider), findsNWidgets(2));
      expect(find.text('Choose a response'), findsNWidgets(2));
      expect(
        find.byKey(const Key('unselected-response-slider')),
        findsNWidgets(2),
      );

      final next = find.widgetWithText(FilledButton, 'Next');
      expect(tester.widget<FilledButton>(next).onPressed, isNull);
      _answer(tester, 0, 2);
      await tester.pump();
      expect(tester.widget<FilledButton>(next).onPressed, isNull);
      _answer(tester, 1, 4);
      await tester.pump();
      expect(tester.widget<FilledButton>(next).onPressed, isNotNull);
      expect(controller.latestCbiSDraft(), containsPair(1, 2));
      expect(controller.latestCbiSDraft(), containsPair(2, 4));

      await tester.tap(next);
      await tester.pump();
      expect(find.text('Questions 3–4 of 25'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Back'));
      await tester.pump();
      expect(find.text('Questions 1–2 of 25'), findsOneWidget);
    },
  );

  testWidgets('restores the page containing the first incomplete item', (
    tester,
  ) async {
    final controller = await _cbiController();
    await controller.saveCbiSDraft(const <int, int>{1: 2, 2: 3, 3: 4});

    await _pumpScreen(tester, controller, startAttempt: false);

    expect(find.text('Questions 3–4 of 25'), findsOneWidget);
    expect(find.text('4 · Frequently'), findsOneWidget);
    expect(find.text('Choose a response'), findsOneWidget);
  });

  testWidgets('uses 13 pages and leaves item 25 alone', (tester) async {
    final controller = await _cbiController();
    await controller.saveCbiSDraft(<int, int>{
      for (var item = 1; item < 25; item++) item: 3,
    });

    await _pumpScreen(tester, controller, startAttempt: false);

    expect(find.text('Question 25 of 25'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    expect(find.text('Choose a response'), findsOneWidget);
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
    expect(find.text('Questions 13–14 of 25'), findsOneWidget);
  });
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
      home: CbiSScreen(controller: controller, startAttempt: startAttempt),
    ),
  );
  await tester.pumpAndSettle();
}

void _answer(WidgetTester tester, int index, int value) {
  tester.widget<Slider>(find.byType(Slider).at(index)).onChanged!(
    value.toDouble(),
  );
}
