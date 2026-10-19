import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/sync/status_sync_coordinator.dart';
import 'package:dwie_cams_app/sync/final_archive_coordinator.dart';
import 'package:dwie_cams_app/ui/participant/study_status_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<AppController> fixture({int day = 1}) async {
    final repository = MemoryStudyRepository();
    await repository.initialize();
    final enrollment = Enrollment(
      participantId: 'DWIE-P001',
      labDate: DateTime(2026, 12, 8),
      protocolVersion: '1.0',
      deploymentId: 'synthetic-deployment',
      enrolledAt: DateTime.utc(2026, 12, 1),
    );
    await repository.saveEnrollment(
      enrollment,
      const StudyProtocolConfig.phase1(),
    );
    for (final type in [EventType.emaSubmitted, EventType.pvtCompleted]) {
      await repository.append(
        StudyEvent.create(
          id: type.name,
          enrollment: enrollment,
          type: type,
          sourceTime: SourceTimestamp.parse('2026-12-01T09:00:00+05:30'),
          appVersion: '1.3.5',
          payload: {
            'period': 'morning',
            'score': 9876,
            'reaction_time_ms': 4321,
            'answers': 'secret response',
          },
        ),
      );
    }
    var id = 0;
    final controller = AppController(
      repository: repository,
      sensingService: FakeSensingService(),
      now: () => SourceTimestamp.parse(
        '2026-12-${day.toString().padLeft(2, '0')}T09:00:00+05:30',
      ),
      newId: () => 'event-${id++}',
      appVersion: '1.3.5',
    );
    await controller.initializeCore();
    addTearDown(controller.shutdown);
    return controller;
  }

  Future<void> open(WidgetTester tester, AppController controller) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: StudyStatusScreen(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('local completion shows task counts, never instrument results', (
    tester,
  ) async {
    await open(tester, await fixture());
    await tester.scrollUntilVisible(find.text('Day 1 of 15'), 200);
    expect(find.text('Morning: 2 of 2 tasks completed'), findsOneWidget);
    expect(find.text('Evening: 0 of 3 tasks completed'), findsOneWidget);
    final text = tester
        .widgetList<Text>(find.byType(Text))
        .map((widget) => widget.data ?? '')
        .join(' ');
    for (final forbidden in [
      '9876',
      '4321',
      'secret response',
      'score',
      'fatigue',
      'burnout',
      'reaction time',
    ]) {
      expect(text.toLowerCase(), isNot(contains(forbidden)));
    }
  });

  for (final entry in <SyncResult, String>{
    SyncResult.notEnabled: 'Status sync is not enabled',
    SyncResult.notPaired: 'Status sync is not paired',
    SyncResult.pending: 'Status sync pending',
    SyncResult.received: 'Status received',
    SyncResult.needsAttention: 'Status sync needs attention',
  }.entries) {
    testWidgets('shows ${entry.key.name} without claiming full data upload', (
      tester,
    ) async {
      final controller = await fixture();
      controller.syncResult = entry.key;
      await open(tester, controller);
      await tester.scrollUntilVisible(find.text(entry.value), 200);
      expect(find.text(entry.value), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('Full study records remain on this phone'),
        200,
      );
      expect(
        find.textContaining('Full study records remain on this phone'),
        findsOneWidget,
      );
      expect(find.textContaining('All data uploaded'), findsNothing);
    });
  }

  testWidgets('lab day has no morning battery and retains evening completion', (
    tester,
  ) async {
    await open(tester, await fixture(day: 8));
    await tester.scrollUntilVisible(find.text('Day 8 of 15'), 200);
    expect(find.text('Morning: no tasks scheduled'), findsOneWidget);
    expect(find.text('Evening: 0 of 1 tasks completed'), findsOneWidget);
    expect(find.text('Lab visit: not completed'), findsOneWidget);
  });

  testWidgets(
    'disabled archive explains status-only sharing and manual export',
    (tester) async {
      await open(tester, await fixture(day: 16));
      await tester.scrollUntilVisible(find.text('Stored securely'), 200);
      expect(find.textContaining('manual encrypted export'), findsWidgets);
      expect(
        find.textContaining('When enabled, the final encrypted archive'),
        findsNothing,
      );
    },
  );

  for (final entry in <FinalArchiveState, String>{
    FinalArchiveState.notEnabled: 'Final upload is not enabled',
    FinalArchiveState.notComplete: 'Final upload waits for study completion',
    FinalArchiveState.pending: 'Final upload pending',
    FinalArchiveState.received: 'Final upload received',
    FinalArchiveState.needsAttention: 'Final upload needs attention',
  }.entries) {
    testWidgets(
      'final upload ${entry.key.name} stays neutral and keeps local records',
      (tester) async {
        final controller = await fixture(day: 16);
        controller.finalArchiveState = entry.key;
        await open(tester, controller);
        await tester.scrollUntilVisible(find.text(entry.value), 200);
        expect(find.text(entry.value), findsOneWidget);
        await tester.scrollUntilVisible(
          find.textContaining('Full study records remain on this phone'),
          200,
        );
        final text = tester
            .widgetList<Text>(find.byType(Text))
            .map((w) => w.data ?? '')
            .join(' ');
        expect(text, contains('Full study records remain on this phone'));
        for (final forbidden in [
          '9876',
          '4321',
          'secret response',
          'score',
          'fatigue',
          'burnout',
          'until researcher export',
        ]) {
          expect(text.toLowerCase(), isNot(contains(forbidden)));
        }
      },
    );
  }
}
