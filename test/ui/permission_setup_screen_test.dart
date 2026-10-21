import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/app/dwie_app.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late MemoryStudyRepository repository;
  late FakeSensingService sensing;
  late AppController controller;

  Future<void> createFixture() async {
    repository = MemoryStudyRepository();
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
    sensing = FakeSensingService(
      permissions: <PermissionKind, PermissionState>{
        PermissionKind.notifications: PermissionState.allowed,
        PermissionKind.physicalActivity: PermissionState.needsSetup,
        PermissionKind.usageAccess: PermissionState.needsSetup,
        PermissionKind.batteryOptimization: PermissionState.unavailable,
      },
    );
    var nextId = 1;
    controller = AppController(
      repository: repository,
      sensingService: sensing,
      now: () => SourceTimestamp.parse('2026-12-01T09:00:00+05:30'),
      newId: () => 'id-${nextId++}',
      appVersion: '1.0.0',
    );
    await controller.initialize();
  }

  testWidgets('shows degraded permission states without blocking study', (
    WidgetTester tester,
  ) async {
    await createFixture();
    try {
      await tester.pumpWidget(DwieApp(controller: controller));
      await tester.pumpAndSettle();

      expect(find.text('Set up study access'), findsOneWidget);
      expect(find.text('Allowed'), findsOneWidget);
      expect(find.textContaining('coverage gap'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('permission-usageAccess')),
        200,
      );
      expect(find.text('Needs setup'), findsNWidgets(2));
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(find.text('Unavailable'), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'Continue with available collection'),
        findsOneWidget,
      );
    } finally {
      controller.dispose();
    }
  });

  testWidgets('refreshes settings when returning to initial setup', (
    tester,
  ) async {
    await createFixture();
    try {
      await tester.pumpWidget(DwieApp(controller: controller));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      sensing.permissions[PermissionKind.physicalActivity] =
          PermissionState.allowed;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(
        controller.permissions[PermissionKind.physicalActivity],
        PermissionState.allowed,
      );
      expect(find.text('Allowed'), findsNWidgets(2));
    } finally {
      controller.dispose();
    }
  });

  testWidgets('requests only the selected permission', (
    WidgetTester tester,
  ) async {
    await createFixture();
    try {
      await tester.pumpWidget(DwieApp(controller: controller));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('permission-usageAccess')));
      await tester.pump();

      expect(sensing.requestedPermissions, <PermissionKind>[
        PermissionKind.usageAccess,
      ]);
    } finally {
      controller.dispose();
    }
  });

  testWidgets(
    'describes the Android battery action without promising exemption',
    (WidgetTester tester) async {
      await createFixture();
      try {
        sensing.permissions[PermissionKind.batteryOptimization] =
            PermissionState.needsSetup;
        await controller.refreshPermissions();
        await tester.pumpWidget(DwieApp(controller: controller));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const Key('permission-batteryOptimization')),
          300,
        );
        expect(
          find.textContaining('allow DWIE Study to run in the background'),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('permission-batteryOptimization')),
        );
        await tester.pump();
        expect(sensing.requestedPermissions, <PermissionKind>[
          PermissionKind.batteryOptimization,
        ]);
      } finally {
        controller.dispose();
      }
    },
  );

  testWidgets('continues to participant mode while required sensing waits', (
    WidgetTester tester,
  ) async {
    await createFixture();
    try {
      await tester.pumpWidget(DwieApp(controller: controller));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.widgetWithText(FilledButton, 'Continue with available collection'),
        300,
      );
      await tester.tap(
        find.widgetWithText(FilledButton, 'Continue with available collection'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Today'), findsWidgets);
      expect(controller.setupComplete, isTrue);
      expect(sensing.isStarted, isFalse);
    } finally {
      controller.dispose();
    }
  });
}
