import 'package:carp_apps_package/apps.dart';
import 'package:carp_mobile_sensing/carp_mobile_sensing.dart';
import 'package:dwie_cams_app/sensing/cams_sensing_service.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'collects historic app usage every 15 minutes without lifecycle trigger',
    () {
      final protocol = buildDwieProtocol(
        Enrollment(
          participantId: 'DWIE-P001',
          labDate: DateTime(2026, 12, 8),
          protocolVersion: '1.0',
          deploymentId: 'deployment-1',
          enrolledAt: DateTime.utc(2026, 12, 1),
        ),
      );

      expect(
        protocol.triggers.values.whereType<AppLifecycleTrigger>(),
        isEmpty,
      );
      final periodic = protocol.triggers.entries.singleWhere(
        (entry) => entry.value is PeriodicTrigger,
      );
      expect(
        (periodic.value as PeriodicTrigger).period,
        const Duration(minutes: 15),
      );

      final control = protocol.taskControls.singleWhere(
        (control) => control.triggerId == int.parse(periodic.key),
      );
      final usageMeasure = control.task!.measures!.single;
      expect(usageMeasure.type, AppsSamplingPackage.APP_USAGE);
      final sampling =
          usageMeasure.overrideSamplingConfiguration
              as HistoricSamplingConfiguration;
      expect(sampling.past, const Duration(minutes: 15));
      expect(sampling.future, Duration.zero);
    },
  );

  test('retains the immediate foreground health task', () {
    final protocol = buildDwieProtocol(
      Enrollment(
        participantId: 'DWIE-P001',
        labDate: DateTime(2026, 12, 8),
        protocolVersion: '1.0',
        deploymentId: 'deployment-1',
        enrolledAt: DateTime.utc(2026, 12, 1),
      ),
    );

    final immediate = protocol.triggers.entries.singleWhere(
      (entry) => entry.value is ImmediateTrigger,
    );
    final control = protocol.taskControls.singleWhere(
      (control) => control.triggerId == int.parse(immediate.key),
    );
    expect(
      control.task!.measures!.map((measure) => measure.type),
      containsAll(<String>[
        DeviceSamplingPackage.HEARTBEAT,
        DeviceSamplingPackage.BATTERY_STATE,
        DeviceSamplingPackage.SCREEN_EVENT,
        SensorSamplingPackage.STEP_EVENT,
      ]),
    );
  });
}
