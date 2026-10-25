import 'package:carp_apps_package/apps.dart';
import 'package:carp_mobile_sensing/carp_mobile_sensing.dart';
import 'package:dwie_cams_app/sensing/cams_sensing_service.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('never installs the aggregate Android app-usage probe', () {
    final protocol = buildDwieProtocol(
      Enrollment(
        participantId: 'DWIE-P999',
        labDate: DateTime(2026, 12, 8),
        protocolVersion: '1.4',
        deploymentId: 'test',
        enrolledAt: DateTime.utc(2026, 12, 1),
      ),
    );
    expect(
      protocol.taskControls
          .expand((control) => control.task!.measures!)
          .map((measure) => measure.type),
      isNot(contains(AppsSamplingPackage.APP_USAGE)),
    );
  });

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
      containsAll(<String>[DeviceSamplingPackage.BATTERY_STATE]),
    );
    expect(
      control.task!.measures!.map((measure) => measure.type),
      isNot(
        contains(
          anyOf(
            DeviceSamplingPackage.HEARTBEAT,
            DeviceSamplingPackage.SCREEN_EVENT,
            SensorSamplingPackage.STEP_EVENT,
          ),
        ),
      ),
    );
  });
}
