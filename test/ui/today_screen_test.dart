import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/app/dwie_app.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<({AppController controller, MemoryStudyRepository repository})>
  buildController(String now) async {
    final repository = MemoryStudyRepository();
    await repository.initialize();
    await repository.saveEnrollment(
      Enrollment(
        participantId: 'DWIE-P001',
        labDate: DateTime(2026, 12, 8),
        protocolVersion: '1.0',
        deploymentId: 'deployment-1',
        enrolledAt: DateTime.utc(2026, 12, 1, 3, 30),
      ),
      const StudyProtocolConfig.phase1(),
    );
    await repository.append(
      StudyEvent.create(
        id: 'setup',
        enrollment: (await repository.loadEnrollment())!,
        type: EventType.setupCompleted,
        sourceTime: SourceTimestamp.parse('2026-12-01T07:00:00+05:30'),
        appVersion: '1.0.0',
        payload: const <String, Object?>{},
      ),
    );
    var id = 0;
    final controller = AppController(
      repository: repository,
      sensingService: FakeSensingService(),
      now: () => SourceTimestamp.parse(now),
      newId: () => 'event-${id++}',
      appVersion: '1.0.0',
    );
    await controller.initialize();
    return (controller: controller, repository: repository);
  }

  testWidgets('shows the active phase, collection health, and EMA timing', (
    WidgetTester tester,
  ) async {
    final fixture = await buildController('2026-12-01T09:00:00+05:30');
    await tester.pumpWidget(DwieApp(controller: fixture.controller));
    await tester.pumpAndSettle();

    expect(find.text('Baseline · Day -7'), findsOneWidget);
    expect(find.text('Collection active'), findsOneWidget);
    expect(find.text('Morning tasks'), findsOneWidget);
    expect(find.text('EMA  ·  PVT'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Start tasks'), findsOneWidget);
    expect(find.text('Evening opens at 6:00 PM'), findsOneWidget);
  });

  testWidgets('navigates to participant status, data, and help pages', (
    WidgetTester tester,
  ) async {
    final fixture = await buildController('2026-12-01T09:00:00+05:30');
    await tester.pumpWidget(DwieApp(controller: fixture.controller));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Status'));
    await tester.pumpAndSettle();
    expect(find.text('Study status'), findsOneWidget);
    expect(find.textContaining('1 Dec 2026 — 15 Dec 2026'), findsOneWidget);

    await tester.tap(find.text('My data'));
    await tester.pumpAndSettle();
    expect(find.text('What this app records'), findsOneWidget);
    expect(find.textContaining('does not record names'), findsOneWidget);

    await tester.tap(find.text('Help'));
    await tester.pumpAndSettle();
    expect(find.text('Help and troubleshooting'), findsOneWidget);
    expect(find.textContaining('participant ID'), findsOneWidget);
  });

  testWidgets('shows ordered lab controls only on Day zero', (
    WidgetTester tester,
  ) async {
    final fixture = await buildController('2026-12-08T09:00:00+05:30');
    await tester.pumpWidget(DwieApp(controller: fixture.controller));
    await tester.pumpAndSettle();

    expect(find.text('Lab day · Day 0'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Start lab session'));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(FilledButton, 'End lab session'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'End lab session'));
    await tester.pumpAndSettle();
    expect(find.text('Lab session complete'), findsOneWidget);
  });
}
