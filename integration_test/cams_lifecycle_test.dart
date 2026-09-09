import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('active collection resumes idempotently after app foreground', (
    WidgetTester tester,
  ) async {
    final repository = MemoryStudyRepository();
    await repository.initialize();
    final enrollment = Enrollment(
      participantId: 'DWIE-P001',
      labDate: DateTime.now().add(const Duration(days: 7)),
      protocolVersion: '1.0',
      deploymentId: 'lifecycle-validation',
      enrolledAt: DateTime.now().toUtc(),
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
        sourceTime: SourceTimestamp.fromDateTime(DateTime.now()),
        appVersion: '1.0.0',
        payload: const <String, Object?>{},
      ),
    );
    final sensing = FakeSensingService();
    var id = 0;
    final controller = AppController(
      repository: repository,
      sensingService: sensing,
      now: () => SourceTimestamp.fromDateTime(DateTime.now()),
      newId: () => 'event-${id++}',
      appVersion: '1.0.0',
    );
    await controller.initialize();
    expect(sensing.isStarted, isTrue);

    await controller.onAppResumed();

    expect(sensing.isStarted, isTrue);
    expect(
      controller.collectionHealth.state,
      isNot(CollectionHealthState.attentionNeeded),
    );
    await controller.shutdown();
    expect(sensing.isStarted, isFalse);
  });
}
