import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/app/dwie_app.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<({AppController controller, FakeSensingService sensing})> fixture(
    CollectionHealth health,
  ) async {
    final repository = MemoryStudyRepository();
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
    final sensing = FakeSensingService(currentHealth: health);
    var id = 0;
    final controller = AppController(
      repository: repository,
      sensingService: sensing,
      now: () => SourceTimestamp.parse('2026-12-01T09:00:00+05:30'),
      newId: () => 'event-${id++}',
      appVersion: '1.0.0',
    );
    await controller.initializeCore();
    await controller.refreshPermissions();
    return (controller: controller, sensing: sensing);
  }

  Future<void> openStatus(WidgetTester tester, AppController controller) async {
    await tester.pumpWidget(DwieApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Status'));
    await tester.pumpAndSettle();
  }

  testWidgets('explains the exact battery settings action', (tester) async {
    final value = await fixture(
      const CollectionHealth(
        state: CollectionHealthState.attentionNeeded,
        code: 'battery_optimization_required',
        message: 'java.lang.IllegalStateException: raw stack detail',
      ),
    );
    await openStatus(tester, value.controller);

    expect(find.text('Allow background activity'), findsOneWidget);
    expect(
      find.textContaining(
        'Settings and allow DWIE Study to run in the background',
      ),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Review setup'), findsOneWidget);
    expect(find.textContaining('java.lang'), findsNothing);
  });

  testWidgets('activity access links to setup while assessments stay open', (
    tester,
  ) async {
    final value = await fixture(
      const CollectionHealth(
        state: CollectionHealthState.attentionNeeded,
        code: 'activity_permission_required',
      ),
    );
    await openStatus(tester, value.controller);

    expect(find.text('Allow physical activity'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Review setup'), findsOneWidget);
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Start tasks'), findsOneWidget);
  });

  testWidgets('foreground service failure offers one retry action', (
    tester,
  ) async {
    final value = await fixture(
      const CollectionHealth(
        state: CollectionHealthState.attentionNeeded,
        code: 'foreground_service_start_failed',
      ),
    );
    await openStatus(tester, value.controller);

    expect(find.text('Background collection paused'), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, 'Retry collection'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Retry collection'));
    await tester.pumpAndSettle();
    expect(value.sensing.isStarted, isTrue);
  });
}
