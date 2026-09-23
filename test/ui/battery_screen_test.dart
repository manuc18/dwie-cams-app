import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/ui/participant/battery_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/test_fixtures.dart';

void main() {
  testWidgets('day two evening shows the fixed EMA Flanker PVT order', (
    tester,
  ) async {
    final controller = AppController(
      repository: await seededRepository(setupComplete: true),
      sensingService: FakeSensingService(),
      now: clockAt('2026-12-02T19:00:00+05:30'),
      newId: sequentialIds(),
      appVersion: '1.2.0',
    );
    await controller.initializeCore();
    await tester.pumpWidget(
      MaterialApp(
        home: BatteryScreen(controller: controller, period: EmaPeriod.evening),
      ),
    );
    expect(find.text('EMA check-in'), findsOneWidget);
    expect(find.text('Arrow matching (Flanker)'), findsOneWidget);
    expect(find.text('Reaction-time task (PVT)'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Start'), findsOneWidget);
  });
}
