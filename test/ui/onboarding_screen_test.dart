import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/app/dwie_app.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/ui/participant/task_preview_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late MemoryStudyRepository repository;
  late FakeSensingService sensing;
  late AppController controller;
  late int nextId;

  setUp(() async {
    repository = MemoryStudyRepository();
    sensing = FakeSensingService();
    nextId = 1;
    controller = AppController(
      repository: repository,
      sensingService: sensing,
      now: () => SourceTimestamp.parse('2026-12-01T09:00:00+05:30'),
      newId: () => 'id-${nextId++}',
      appVersion: '1.0.0',
    );
    await controller.initialize();
    addTearDown(controller.dispose);
  });

  testWidgets('explains the study before consent acknowledgment', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(DwieApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('Your 15-day DWIE study'), findsOneWidget);
    expect(find.textContaining('two short check-ins'), findsOneWidget);
    expect(find.textContaining('phone activity'), findsWidgets);
    expect(find.textContaining('does not collect'), findsOneWidget);
    expect(
      find.textContaining('messages, audio, photos, video'),
      findsOneWidget,
    );
    final continueButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Continue'),
    );
    expect(continueButton.onPressed, isNull);

    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.pump();

    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue'))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('debug preview opens tasks before enrollment', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      DwieApp(
        controller: controller,
        taskPreviewBuilder: (controller) =>
            TaskPreviewScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Preview tasks'), findsOneWidget);
    await tester.ensureVisible(find.text('Preview tasks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preview tasks'));
    await tester.pumpAndSettle();

    expect(find.text('Task preview'), findsOneWidget);
    expect(find.text('CBI-S'), findsOneWidget);
    expect(find.text('Flanker'), findsOneWidget);
  });

  testWidgets('production app hides pre-enrollment preview by default', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(DwieApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('Preview tasks'), findsNothing);
  });

  testWidgets('rejects an invalid participant ID', (WidgetTester tester) async {
    await tester.pumpWidget(DwieApp(controller: controller));
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Continue'));
    await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('participant-id-field')),
      'P001',
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Review enrollment'));
    await tester.pump();

    expect(find.text('Use the format DWIE-P001'), findsOneWidget);
  });

  testWidgets('confirms the derived schedule before enrollment', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(DwieApp(controller: controller));
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Continue'));
    await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('participant-id-field')),
      'DWIE-P001',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Review enrollment'));
    await tester.pumpAndSettle();

    expect(find.text('Confirm study dates'), findsOneWidget);
    expect(find.text('1 Dec 2026'), findsOneWidget);
    expect(find.text('8 Dec 2026'), findsOneWidget);
    expect(find.text('15 Dec 2026'), findsOneWidget);
    expect(find.text('Protocol 1.4'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Start setup'));
    await tester.pumpAndSettle();

    expect(find.text('Set up study access'), findsOneWidget);
    expect((await repository.loadEnrollment())?.participantId, 'DWIE-P001');
  });
}
