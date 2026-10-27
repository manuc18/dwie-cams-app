import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/ui/participant/post_task_rating_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_fixtures.dart';

void main() {
  testWidgets('preview shows the requested questions and requires each answer', (
    tester,
  ) async {
    final controller = AppController(
      repository: await seededRepository(setupComplete: true),
      sensingService: FakeSensingService(),
      now: clockAt('2026-12-08T09:00:00+05:30'),
      newId: sequentialIds(),
      appVersion: '1.3.13',
    );
    await controller.initializeCore();
    await tester.pumpWidget(
      MaterialApp(
        home: PostTaskRatingScreen(controller: controller, previewMode: true),
      ),
    );
    expect(find.text('Post-Task Stress and Experience Rating'), findsOneWidget);
    expect(
      find.text('How stressed did you feel while performing this task?'),
      findsOneWidget,
    );
    expect(
      find.text(
        'How rushed or pressured did you feel to respond within the available time?',
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue'))
          .onPressed,
      isNull,
    );
  });
}
