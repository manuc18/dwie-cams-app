import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/study/pvt.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/ui/participant/pvt_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/test_fixtures.dart';

void main() {
  testWidgets('runs practice before a scored PVT completion', (tester) async {
    final repository = await seededRepository(setupComplete: true);
    final controller = AppController(
      repository: repository,
      sensingService: FakeSensingService(),
      now: clockAt('2026-12-01T08:00:00+05:30'),
      newId: sequentialIds(),
      appVersion: '1.2.0',
    );
    await controller.initializeCore();
    await controller.submitEma(
      EmaResponse(
        period: EmaPeriod.morning,
        scores: const <String, int>{
          'mental_fatigue_now': 4,
          'stress_now': 4,
          'emotional_drain_now': 4,
          'sleep_quality_last_night': 4,
          'capability_for_demands_today': 4,
        },
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PvtScreen(
          controller: controller,
          period: EmaPeriod.morning,
          protocol: const PvtProtocol(
            practiceDuration: Duration(milliseconds: 1),
            scoredDuration: Duration(milliseconds: 2),
            minimumDelay: Duration.zero,
            maximumDelay: Duration.zero,
            responseTimeout: Duration(milliseconds: 20),
            lapseThresholdMs: 355,
          ),
          lockOrientation: false,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Practice'), findsOneWidget);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 5));
    }
    expect(await repository.events(type: EventType.taskStarted), hasLength(1));
  });
}
