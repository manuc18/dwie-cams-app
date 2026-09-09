import 'dart:ui';

import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/app/dwie_app.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/ui/participant/participant_home_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('participant Today screen fits a compact Android viewport', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = MemoryStudyRepository();
    await repository.initialize();
    final enrollment = Enrollment(
      participantId: 'DWIE-P001',
      labDate: DateTime(2026, 12, 8),
      protocolVersion: '1.0',
      deploymentId: 'visual-fixture',
      enrolledAt: DateTime.utc(2026, 12, 1),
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
    final controller = AppController(
      repository: repository,
      sensingService: FakeSensingService(),
      now: () => SourceTimestamp.parse('2026-12-01T09:00:00+05:30'),
      newId: () => 'event-${id++}',
      appVersion: '1.0.0',
    );
    await controller.initialize();

    await tester.pumpWidget(DwieApp(controller: controller));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      find.byType(ParticipantHomeScreen),
      matchesGoldenFile('goldens/participant_today_360x640.png'),
    );
  });
}
