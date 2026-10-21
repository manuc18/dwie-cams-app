import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/app/theme.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/lab_assessment.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/ui/participant/help_screen.dart';
import 'package:dwie_cams_app/ui/participant/task_preview_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_fixtures.dart';

void main() {
  testWidgets('Help hides UI test tools unless a debug callback is supplied', (
    tester,
  ) async {
    final fixture = await _fixture();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: HelpScreen(controller: fixture.controller)),
      ),
    );
    expect(find.text('UI test tools'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HelpScreen(
            controller: fixture.controller,
            onTaskPreview: () {},
          ),
        ),
      ),
    );
    expect(find.text('UI test tools'), findsOneWidget);
  });

  testWidgets('preview menu opens CBI-S without writing study data', (
    tester,
  ) async {
    final fixture = await _fixture();
    final before = (await fixture.repository.events())
        .where((event) => event.type != EventType.collectionHealth)
        .toList();

    await tester.pumpWidget(
      MaterialApp(
        theme: DwieTheme.light,
        home: TaskPreviewScreen(controller: fixture.controller),
      ),
    );
    expect(find.text('Task preview'), findsOneWidget);
    expect(find.text('Morning EMA'), findsOneWidget);
    expect(find.text('Evening EMA'), findsOneWidget);
    expect(find.text('PVT-B'), findsOneWidget);
    expect(find.text('Flanker'), findsOneWidget);
    expect(find.text('CBI-S'), findsOneWidget);

    await tester.tap(find.text('CBI-S'));
    await tester.pumpAndSettle();
    expect(find.text('Questions 1–3 of 25'), findsOneWidget);

    final slider = find.byKey(const Key('response-slider')).first;
    final rect = tester.getRect(slider);
    await tester.tapAt(Offset(rect.center.dx, rect.center.dy));
    await tester.pump();

    expect(
      (await fixture.repository.events())
          .where((event) => event.type != EventType.collectionHealth)
          .map((event) => event.toJson())
          .toList(),
      before.map((event) => event.toJson()).toList(),
    );
    expect(fixture.controller.latestCbiSDraft(), isEmpty);
  });

  testWidgets('lab questionnaire previews do not write study data', (
    tester,
  ) async {
    final fixture = await _fixture();
    final before = (await fixture.repository.events())
        .where((event) => event.type != EventType.collectionHealth)
        .toList();

    await tester.pumpWidget(
      MaterialApp(
        theme: DwieTheme.light,
        home: TaskPreviewScreen(controller: fixture.controller),
      ),
    );
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lab day PSS-10'));
    await tester.pumpAndSettle();

    final slider = find.byKey(const Key('response-slider')).first;
    await tester.tapAt(tester.getRect(slider).center);
    await tester.pump();

    expect(
      (await fixture.repository.events())
          .where((event) => event.type != EventType.collectionHealth)
          .map((event) => event.toJson())
          .toList(),
      before.map((event) => event.toJson()).toList(),
    );
    expect(
      fixture.controller.latestLabQuestionnaireDraft(
        instrument: 'pss-10-en-v1',
        phase: LabAssessmentPhase.preExperiment,
      ),
      isEmpty,
    );
  });

  testWidgets('preview exposes the after-experiment VAS-F separately', (
    tester,
  ) async {
    final fixture = await _fixture();
    final before = (await fixture.repository.events())
        .where((event) => event.type != EventType.collectionHealth)
        .toList();

    await tester.pumpWidget(
      MaterialApp(
        theme: DwieTheme.light,
        home: TaskPreviewScreen(controller: fixture.controller),
      ),
    );
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();

    expect(find.text('Lab day VAS-F · Before experiment'), findsOneWidget);
    expect(find.text('Lab day VAS-F · After experiment'), findsOneWidget);
    await tester.tap(find.text('Lab day VAS-F · After experiment'));
    await tester.pumpAndSettle();

    expect(find.text('VAS-F · After experiment'), findsOneWidget);
    await tester.tap(find.byKey(const Key('vas-control-1')));
    await tester.pump();

    expect(
      (await fixture.repository.events())
          .where((event) => event.type != EventType.collectionHealth)
          .map((event) => event.toJson())
          .toList(),
      before.map((event) => event.toJson()).toList(),
    );
    expect(
      fixture.controller.latestLabQuestionnaireDraft(
        instrument: 'vas-f-electronic-0-100-v1',
        phase: LabAssessmentPhase.postExperiment,
      ),
      isEmpty,
    );
  });

  testWidgets('Flanker preview starts practice without creating an attempt', (
    tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (_) async => null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final fixture = await _fixture();

    await tester.pumpWidget(
      MaterialApp(
        theme: DwieTheme.light,
        home: TaskPreviewScreen(controller: fixture.controller),
      ),
    );
    await tester.tap(find.text('Flanker'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('flanker-start-practice')));
    await tester.pumpAndSettle();
    expect(find.text('Landscape mode'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('flanker-begin-practice')))
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.byKey(const Key('flanker-begin-practice')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));

    expect(find.textContaining('Practice'), findsOneWidget);
    expect(
      await fixture.repository.events(type: EventType.taskStarted),
      isEmpty,
    );
  });
}

Future<({AppController controller, MemoryStudyRepository repository})>
_fixture() async {
  final repository = await seededRepository(setupComplete: true);
  final controller = AppController(
    repository: repository,
    sensingService: FakeSensingService(),
    now: clockAt('2026-12-03T12:00:00+05:30'),
    newId: sequentialIds(),
    appVersion: '1.3.1',
  );
  await controller.initializeCore();
  addTearDown(controller.dispose);
  return (controller: controller, repository: repository);
}
