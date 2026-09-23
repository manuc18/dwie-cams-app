import 'dart:async';

import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_fixtures.dart';

void main() {
  test('sensing failure does not fail core initialization', () async {
    final controller = AppController(
      repository: await seededRepository(setupComplete: true),
      sensingService: ThrowingSensingService(StateError('wake lock missing')),
      now: clockAt('2026-12-01T08:00:00+05:30'),
      newId: sequentialIds(),
      appVersion: '1.2.0',
    );

    await controller.initializeCore();
    await controller.initializeBackgroundServices();

    expect(controller.isInitialized, isTrue);
    expect(controller.enrollment, activeEnrollment);
    expect(
      controller.collectionHealth.state,
      CollectionHealthState.attentionNeeded,
    );
    expect(controller.collectionHealth.code, 'foreground_service_start_failed');
  });

  test('concurrent collection retries perform one sensing start', () async {
    final pendingStart = Completer<void>();
    final sensing = CountingSensingService(startCompleter: pendingStart);
    final controller = await enrolledController(sensing: sensing);
    await controller.initializeCore();

    final retries = <Future<void>>[
      controller.retryCollection(),
      controller.retryCollection(),
    ];
    await Future<void>.delayed(Duration.zero);
    expect(sensing.startCalls, 1);
    pendingStart.complete();
    await Future.wait(retries);
  });
}
