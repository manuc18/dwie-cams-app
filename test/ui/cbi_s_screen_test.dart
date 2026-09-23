import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/ui/participant/cbi_s_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/test_fixtures.dart';

void main() {
  testWidgets('starts CBI-S without a default and shows 25-item progress', (
    tester,
  ) async {
    final controller = AppController(
      repository: await seededRepository(setupComplete: true),
      sensingService: FakeSensingService(),
      now: clockAt('2026-12-01T19:00:00+05:30'),
      newId: sequentialIds(),
      appVersion: '1.2.0',
    );
    await controller.initializeCore();
    await tester.pumpWidget(
      MaterialApp(
        home: CbiSScreen(controller: controller, startAttempt: false),
      ),
    );
    expect(find.text('Question 1 of 25'), findsOneWidget);
    expect(find.text('Move the slider to choose 1–7'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Next'))
          .onPressed,
      isNull,
    );
  });
}
