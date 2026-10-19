import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/app/dwie_app.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/ui/participant/ema_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late MemoryStudyRepository repository;
  late AppController controller;

  setUp(() async {
    repository = MemoryStudyRepository();
    await repository.initialize();
    final enrollment = Enrollment(
      participantId: 'DWIE-P001',
      labDate: DateTime(2026, 12, 8),
      protocolVersion: '1.0',
      deploymentId: 'deployment-1',
      enrolledAt: DateTime.utc(2026, 12, 1, 3, 30),
    );
    await repository.saveEnrollment(
      enrollment,
      const StudyProtocolConfig.phase1(),
    );
    await repository.append(
      StudyEvent.create(
        id: 'setup',
        enrollment: enrollment,
        type: EventType.setupCompleted,
        sourceTime: SourceTimestamp.parse('2026-12-01T07:00:00+05:30'),
        appVersion: '1.0.0',
        payload: const <String, Object?>{},
      ),
    );
    var id = 0;
    controller = AppController(
      repository: repository,
      sensingService: FakeSensingService(),
      now: () => SourceTimestamp.parse('2026-12-01T09:00:00+05:30'),
      newId: () => 'event-${id++}',
      appVersion: '1.0.0',
    );
    await controller.initialize();
    addTearDown(controller.dispose);
  });

  testWidgets('requires each answer, reviews, and stores one immutable EMA', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(DwieApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Start tasks'));
    await tester.pumpAndSettle();
    expect(find.text('Complete in order'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Start'));
    await tester.pumpAndSettle();

    expect(find.text('Question 1 of 5'), findsOneWidget);
    expect(
      find.text('How mentally fatigued do you feel right now?'),
      findsOneWidget,
    );
    expect(find.text('1  Not at all'), findsOneWidget);
    expect(find.text('7  Extremely'), findsOneWidget);
    var next = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Next'),
    );
    expect(next.onPressed, isNull);

    for (final value in <int>[4, 3, 5, 7, 6]) {
      final slider = find.byKey(const Key('response-slider'));
      final rect = tester.getRect(slider);
      final fraction = (value - 1) / 6;
      await tester.tapAt(
        Offset(rect.left + 14 + (rect.width - 28) * fraction, rect.center.dy),
      );
      await tester.pump();
      final label = value == 6 ? 'Review answers' : 'Next';
      await tester.tap(find.widgetWithText(FilledButton, label));
      await tester.pumpAndSettle();
    }

    expect(find.text('Review your answers'), findsOneWidget);
    expect(
      find.text('How mentally fatigued do you feel right now?'),
      findsOneWidget,
    );
    expect(find.text('4'), findsOneWidget);
    expect(find.text('How well did you sleep last night?'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Submit check-in'));
    await tester.pumpAndSettle();

    expect(find.text('EMA check-in'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('Reaction-time task (PVT)'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Continue'), findsOneWidget);
    final submitted = await repository.events(type: EventType.emaSubmitted);
    expect(submitted, hasLength(1));
    expect(submitted.single.payload['attempt_id'], isNotEmpty);
  });

  testWidgets('shows the approved evening instrument', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: EmaScreen(
          controller: controller,
          period: EmaPeriod.evening,
          startAttempt: false,
        ),
      ),
    );

    expect(find.text('Evening check-in'), findsOneWidget);
    expect(
      find.text('How mentally demanding was your day today?'),
      findsOneWidget,
    );
    expect(find.text('Question 1 of 5'), findsOneWidget);
  });
}
