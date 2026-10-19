import 'dart:async';

import 'package:carp_apps_package/apps.dart';
import 'package:carp_connectivity_package/connectivity.dart';
import 'package:carp_core/carp_core.dart' hide Smartphone;
import 'package:carp_mobile_sensing/carp_mobile_sensing.dart';
import 'package:permission_handler/permission_handler.dart';

import '../storage/study_repository.dart';
import '../storage/reset_file_lease.dart';
import '../study/study_models.dart';
import 'android_study_bridge.dart';
import 'sensing_service.dart';
import 'sensing_write_drain.dart';

/// Builds the local Phase 1 sensing protocol.
///
/// CARP's [PeriodicTrigger] fires immediately whenever sensing resumes and then
/// once per period. [HistoricSamplingConfiguration.lastTime] is advanced by
/// CARP after each successful measurement, so app-usage reads continue from
/// the preceding checkpoint instead of repeatedly querying the same history.
SmartphoneStudyProtocol buildDwieProtocol(Enrollment enrollment) {
  final phone = Smartphone();
  final protocol = SmartphoneStudyProtocol(
    ownerId: 'DWIE',
    name: 'DWIE Phase 1 ${enrollment.protocolVersion}',
    applicationName: 'dwie_cams_app',
  )..addPrimaryDevice(phone);
  protocol.addParticipantRole(ParticipantRole('Participant'));
  protocol.addTaskControl(
    ImmediateTrigger(),
    BackgroundTask(
      measures: <Measure>[
        Measure(type: DeviceSamplingPackage.HEARTBEAT),
        Measure(type: DeviceSamplingPackage.BATTERY_STATE),
        Measure(type: DeviceSamplingPackage.SCREEN_EVENT),
        Measure(type: SensorSamplingPackage.STEP_EVENT),
        Measure(type: ConnectivitySamplingPackage.CONNECTIVITY),
      ],
    ),
    phone,
  );
  protocol.addTaskControl(
    PeriodicTrigger(period: const Duration(minutes: 15)),
    BackgroundTask(
      measures: <Measure>[
        Measure(
          type: AppsSamplingPackage.APP_USAGE,
          samplingConfiguration: HistoricSamplingConfiguration(
            past: const Duration(minutes: 15),
            future: Duration.zero,
          ),
        ),
      ],
    ),
    phone,
  );
  return protocol;
}

final class CamsSensingService implements SensingService {
  CamsSensingService({
    required StudyRepository repository,
    required AndroidStudyBridge androidBridge,
    required String appVersion,
    required SensingIdProvider newId,
    this.sensingLeasePath,
  }) : _repository = repository,
       _androidBridge = androidBridge,
       _appVersion = appVersion,
       _newId = newId;

  final StudyRepository _repository;
  final AndroidStudyBridge _androidBridge;
  final String _appVersion;
  final SensingIdProvider _newId;
  final String? sensingLeasePath;
  ResetFileLease? _sensingLease;
  late CamsMeasurementMapper _mapper;
  final SmartPhoneClientManager _client = SmartPhoneClientManager();
  final StreamController<CollectionHealth> _healthController =
      StreamController<CollectionHealth>.broadcast();
  StreamSubscription<Measurement>? _measurementSubscription;
  bool _started = false;
  bool _accepting = false;
  final _writes = SensingWriteDrain();

  @override
  Stream<CollectionHealth> get health => _healthController.stream;

  @override
  Future<Map<PermissionKind, PermissionState>> permissionStates() async {
    Future<PermissionState> stateFor(Future<bool> check) async {
      try {
        return await check
            ? PermissionState.allowed
            : PermissionState.needsSetup;
      } on Object {
        return PermissionState.unavailable;
      }
    }

    final notification = await Permission.notification.status;
    final activity = await Permission.activityRecognition.status;
    return <PermissionKind, PermissionState>{
      PermissionKind.notifications: notification.isGranted
          ? PermissionState.allowed
          : PermissionState.needsSetup,
      PermissionKind.physicalActivity: activity.isGranted
          ? PermissionState.allowed
          : PermissionState.needsSetup,
      PermissionKind.usageAccess: await stateFor(
        _androidBridge.hasUsageAccess(),
      ),
      PermissionKind.batteryOptimization: await stateFor(
        _androidBridge.isIgnoringBatteryOptimizations(),
      ),
    };
  }

  @override
  Future<void> request(PermissionKind permission) async {
    switch (permission) {
      case PermissionKind.notifications:
        await Permission.notification.request();
      case PermissionKind.physicalActivity:
        await Permission.activityRecognition.request();
      case PermissionKind.usageAccess:
        await _androidBridge.openUsageAccessSettings();
      case PermissionKind.batteryOptimization:
        await _androidBridge.openBatteryOptimizationSettings();
    }
  }

  @override
  Future<void> start(Enrollment enrollment) async {
    if (_started) {
      await resume();
      return;
    }
    final leasePath = sensingLeasePath;
    if (leasePath != null) _sensingLease ??= ResetFileLease.acquire(leasePath);
    try {
      await _startCollection(enrollment);
    } on Object {
      await _measurementSubscription?.cancel();
      _measurementSubscription = null;
      await _writes.drain();
      _sensingLease?.close();
      _sensingLease = null;
      rethrow;
    }
  }

  Future<void> _startCollection(Enrollment enrollment) async {
    SamplingPackageRegistry().register(AppsSamplingPackage());
    SamplingPackageRegistry().register(ConnectivitySamplingPackage());
    _mapper = CamsMeasurementMapper(
      enrollment: enrollment,
      appVersion: _appVersion,
      appCategoryLookup: _androidBridge,
      newId: _newId,
    );
    await _client.configure(
      enableNotifications: false,
      enableBackgroundMode: true,
      askForPermissions: false,
      backgroundNotificationTitle: 'DWIE Study is collecting',
      backgroundNotificationText: 'Your approved study sensors are active.',
    );

    final protocol = buildDwieProtocol(enrollment);
    final phone = protocol.primaryDevice as Smartphone;

    var study = _client.getStudy(enrollment.deploymentId, phone.roleName);
    study ??= await _client.addStudyFromProtocol(
      protocol,
      enrollment.deploymentId,
    );
    await _client.tryDeployment(study.studyDeploymentId, study.deviceRoleName);
    _accepting = true;
    _measurementSubscription = _client.measurements.listen(
      (Measurement measurement) {
        if (!_accepting) return;
        unawaited(_writes.track(_processMeasurement(measurement)));
      },
      onError: (Object error, StackTrace stackTrace) {
        _healthController.add(
          CollectionHealth(
            state: CollectionHealthState.attentionNeeded,
            message: error.toString(),
          ),
        );
      },
    );
    _client.resume();
    _started = true;
    _healthController.add(
      const CollectionHealth(state: CollectionHealthState.collecting),
    );
  }

  Future<void> _processMeasurement(Measurement measurement) async {
    try {
      final result = await _mapper.map(
        measurement.toJson().cast<String, Object?>(),
      );
      for (final event in result.events) {
        await _repository.append(event);
      }
      if (result.events.isNotEmpty) {
        _healthController.add(
          CollectionHealth(
            state: CollectionHealthState.collecting,
            lastSampleAt: result.events.last.sourceTime.utcTimestamp,
          ),
        );
      }
    } on Object catch (error) {
      _healthController.add(
        CollectionHealth(
          state: CollectionHealthState.attentionNeeded,
          message: error.toString(),
        ),
      );
    }
  }

  @override
  Future<void> pause() async {
    _client.pause();
  }

  @override
  Future<void> resume() async {
    _client.resume();
  }

  @override
  Future<void> stop() async {
    _accepting = false;
    _client.pause();
    await _measurementSubscription?.cancel();
    _measurementSubscription = null;
    await _writes.drain();
    _sensingLease?.close();
    _sensingLease = null;
    _started = false;
    _healthController.add(
      const CollectionHealth(state: CollectionHealthState.stopped),
    );
  }

  @override
  Future<void> dispose() async {
    await stop();
    _client.dispose();
    await _healthController.close();
  }
}
