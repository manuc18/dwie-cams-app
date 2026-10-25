import 'dart:async';

import 'package:carp_connectivity_package/connectivity.dart';
import 'package:carp_core/carp_core.dart' hide Smartphone;
import 'package:carp_mobile_sensing/carp_mobile_sensing.dart';
import 'package:flutter_background/flutter_background.dart';
import 'package:permission_handler/permission_handler.dart';

import '../storage/study_repository.dart';
import '../storage/reset_file_lease.dart';
import '../study/study_models.dart';
import 'android_study_bridge.dart';
import 'app_usage_collector.dart';
import 'sensing_service.dart';
import 'native_sensing_collector.dart';

/// App usage is intentionally absent: Android daily usage buckets are not
/// interval measurements. The consent-bounded event collector handles usage.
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
      measures: [
        Measure(type: DeviceSamplingPackage.BATTERY_STATE),
        Measure(type: ConnectivitySamplingPackage.CONNECTIVITY),
      ],
    ),
    phone,
  );
  return protocol;
}

/// Runtime seam keeps native SDK lifecycle separate from mapping/persistence.
abstract interface class CamsRuntime implements NativeSensingSource {
  Future<void> configure();
  Future<bool> enableBackground();
  Future<void> disableBackground();
  Future<Stream<Measurement>> openStudy(Enrollment enrollment);
  Future<void> deploy();
  void resume();
  void pause();
  Future<void> removeStudies();
}

final class _SdkRuntime implements CamsRuntime {
  _SdkRuntime(this.bridge);
  final AndroidStudyBridge bridge;
  @override
  Future<void> startMonitor(String id, DateTime start, DateTime end) =>
      bridge.startMonitor(id, start, end);
  @override
  Future<Map<String, Object?>> readMonitor() => bridge.readMonitor();
  @override
  Future<void> acknowledgeMonitor(String run, int sequence) =>
      bridge.acknowledgeMonitor(run, sequence);
  @override
  Future<void> stopMonitor() => bridge.stopMonitor();
  final SmartPhoneClientManager _client = SmartPhoneClientManager();
  SmartphoneStudy? _study;
  SmartphoneStudyController? _controller;
  bool _backgroundInitialized = false;
  bool _configured = false;
  @override
  Future<void> configure() async {
    SamplingPackageRegistry().register(ConnectivitySamplingPackage());
    await _client.configure(
      enableNotifications: false,
      enableBackgroundMode: false,
      askForPermissions: false,
    );
    _configured = true;
  }

  @override
  Future<bool> enableBackground() async {
    _backgroundInitialized = await FlutterBackground.initialize(
      androidConfig: const FlutterBackgroundAndroidConfig(
        notificationTitle: 'DWIE Study is collecting',
        notificationText: 'Your approved study sensors are active.',
        notificationIcon: AndroidResource(
          name: 'ic_launcher',
          defType: 'drawable',
        ),
        enableWifiLock: false,
        shouldRequestBatteryOptimizationsOff: false,
      ),
    );
    if (!_backgroundInitialized) return false;
    if (!await FlutterBackground.hasPermissions) return false;
    return await FlutterBackground.enableBackgroundExecution();
  }

  @override
  Future<void> disableBackground() async {
    if (_backgroundInitialized) {
      if (!await FlutterBackground.disableBackgroundExecution()) {
        throw StateError('Background collection could not stop');
      }
    }
  }

  @override
  Future<Stream<Measurement>> openStudy(Enrollment enrollment) async {
    _study = await _client.addStudyFromProtocol(
      buildDwieProtocol(enrollment),
      enrollment.deploymentId,
    );
    _controller = _client.getStudyController(_study!);
    return _controller!.measurements;
  }

  @override
  Future<void> deploy() async {
    final study = _study!;
    final controller = _controller!;
    final ready = Completer<ExecutorState>();
    final subscription = controller.executor.stateEvents.listen((state) {
      if (state != ExecutorState.Created && !ready.isCompleted) {
        ready.complete(state);
      }
    });
    try {
      await _client.tryDeployment(
        study.studyDeploymentId,
        study.deviceRoleName,
      );
      final state = controller.executor.state == ExecutorState.Created
          ? await ready.future.timeout(const Duration(seconds: 30))
          : controller.executor.state;
      if (state == ExecutorState.Undefined || state == ExecutorState.Disposed) {
        throw StateError('Sensor deployment failed');
      }
    } finally {
      await subscription.cancel();
    }
  }

  @override
  void resume() => _controller?.resume();
  @override
  void pause() => _controller?.pause();
  @override
  Future<void> removeStudies() async {
    if (!_configured) return;
    for (final study in _client.studies.toList()) {
      await _client.removeStudy(study.studyDeploymentId, study.deviceRoleName);
    }
    _study = null;
    _controller = null;
  }
}

final class CamsSensingService implements SensingService, SensingFlushService {
  CamsSensingService({
    required StudyRepository repository,
    required AndroidStudyBridge androidBridge,
    required String appVersion,
    required SensingIdProvider newId,
    this.sensingLeasePath,
    CamsRuntime? runtime,
    DateTime Function()? now,
    AppUsageReader? usageReader,
  }) : _repository = repository,
       _androidBridge = androidBridge,
       _appVersion = appVersion,
       _newId = newId,
       _runtime = runtime ?? _SdkRuntime(androidBridge),
       _now = now ?? DateTime.now,
       _usageReader = usageReader ?? androidBridge.readAppUsage;
  final String? sensingLeasePath;
  ResetFileLease? _sensingLease;
  final StudyRepository _repository;
  final AndroidStudyBridge _androidBridge;
  final String _appVersion;
  final SensingIdProvider _newId;
  final CamsRuntime _runtime;
  final DateTime Function() _now;
  final AppUsageReader _usageReader;
  final _healthController = StreamController<CollectionHealth>.broadcast(
    sync: true,
  );
  StreamSubscription<Measurement>? _subscription;
  Future<void> _lifecycle = Future.value(), _writes = Future.value();
  Object? _writeFailure;
  CamsMeasurementMapper? _mapper;
  Enrollment? _enrollment;
  AppUsageCollector? _usage;
  NativeSensingCollector? _native;
  DateTime? _start, _end, _lastSample, _runStartedAt;
  Timer? _usageTimer, _expiryTimer, _watchdog, _nativeTimer;
  bool _accepting = false, _started = false, _paused = false, _closed = false;
  String? _usageError;
  final _diagnostics = <String>{};
  @override
  Stream<CollectionHealth> get health => _healthController.stream;
  Future<void> _exclusive(Future<void> Function() action) {
    final result = _lifecycle.then((_) => action());
    _lifecycle = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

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
  Future<void> start(Enrollment enrollment) =>
      _exclusive(() => _startRun(enrollment));
  Future<void> _startRun(Enrollment enrollment) async {
    if (_closed) throw StateError('Sensing is disposed');
    if (_started &&
        (_now().toUtc().isBefore(_start!) || !_now().toUtc().isBefore(_end!))) {
      await _stopRun();
      return;
    }
    if (_started && _enrollment?.deploymentId == enrollment.deploymentId) {
      // The native queue can remain healthy while Dart timers/UI are suspended.
      // Drain it before deciding that the runtime needs destructive recreation.
      await _collectNative();
    }
    if (_started &&
        _enrollment?.deploymentId == enrollment.deploymentId &&
        _samplesStale) {
      // A suspended SDK controller may no longer deliver its streams. Recreate
      // it on resume/retry; never count the silent interval as observations.
      _queueDiagnostic('sensing_stale');
      await _stopRun();
    }
    if (_started && _enrollment?.deploymentId == enrollment.deploymentId) {
      if (!await _runtime.enableBackground()) {
        _signal('background_enable_failed');
        throw StateError('Background unavailable');
      }
      _accepting = true;
      _paused = false;
      _runtime.resume();
      await _native?.begin();
      _scheduleTimers();
      await _collectUsage();
      _report();
      return;
    }
    if (_started) await _stopRun();
    final protocol =
        await _repository.loadProtocol() ?? const StudyProtocolConfig.phase1();
    final day = enrollment.labDate;
    final scheduledStart = DateTime(
      day.year,
      day.month,
      day.day - protocol.baselineDays,
    ).toUtc();
    _start = enrollment.enrolledAt.isAfter(scheduledStart)
        ? enrollment.enrolledAt.toUtc()
        : scheduledStart;
    _end = DateTime(
      day.year,
      day.month,
      day.day + protocol.followUpDays + 1,
    ).toUtc();
    final clock = _now().toUtc();
    if (clock.isBefore(_start!) || !clock.isBefore(_end!)) return;
    _enrollment = enrollment;
    _runStartedAt = _now().toUtc();
    _diagnostics.clear();
    _lastSample = null;
    _writeFailure = null;
    _usageError = null;
    _mapper = CamsMeasurementMapper(
      enrollment: enrollment,
      appVersion: _appVersion,
      appCategoryLookup: _androidBridge,
      newId: _newId,
    );
    _usage = AppUsageCollector(
      repository: _repository,
      enrollment: enrollment,
      appVersion: _appVersion,
      reader: _usageReader,
      start: _start!,
      end: _end!,
      now: _now,
    );
    _native = NativeSensingCollector(
      repository: _repository,
      source: _runtime,
      enrollment: enrollment,
      appVersion: _appVersion,
      start: _start!,
      end: _end!,
      now: _now,
    );
    try {
      final leasePath = sensingLeasePath;
      if (leasePath != null) {
        _sensingLease ??= ResetFileLease.acquire(leasePath);
      }
      await _runtime.configure();
      // Remove all restored SDK studies; none may keep sampling under a new ID.
      await _runtime.removeStudies();
      if (!await _runtime.enableBackground()) {
        throw StateError('Background unavailable');
      }
      await _native!.begin();
      _lastSample = _native!.lastSampleAt;
      final stream = await _runtime.openStudy(enrollment);
      _accepting = true;
      _subscription = stream.listen(
        _accept,
        onError: (Object _, StackTrace _) {
          _queueDiagnostic('sensor_stream_error');
          _signal('sensor_stream_error');
        },
      );
      await _runtime.deploy();
      _started = true;
      _paused = false;
      _runtime.resume();
      _scheduleTimers();
      await _collectUsage();
      _report();
    } on Object {
      _accepting = false;
      await _subscription?.cancel();
      _subscription = null;
      await _writes;
      await _cleanupRuntime();
      _signal('background_or_deployment_failed');
      rethrow;
    }
  }

  void _accept(Measurement measurement) {
    if (!_accepting) return;
    final mapper = _mapper!;
    _writes = _writes
        .then((_) async {
          final time = DateTime.fromMicrosecondsSinceEpoch(
            measurement.sensorStartTime,
            isUtc: true,
          );
          if (time.isBefore(_start!) || !time.isBefore(_end!)) return;
          if (time.isAfter(_now().toUtc().add(const Duration(minutes: 5)))) {
            await _recordDiagnostic('future_measurement');
            return;
          }
          final result = await mapper.map(
            measurement.toJson().cast<String, Object?>(),
          );
          if (result.ignoredReason != null) {
            if (result.ignoredReason != 'unsupported_type') {
              await _recordDiagnostic(result.ignoredReason!);
            }
            return;
          }
          for (final event in result.events) {
            await _repository.append(event);
          }
          if (result.events.isNotEmpty) {
            final sample = result.events.last.sourceTime.utcTimestamp;
            if (_lastSample == null || sample.isAfter(_lastSample!)) {
              _lastSample = sample;
            }
            _report();
          }
        })
        .catchError((Object error, StackTrace stack) {
          _writeFailure = error;
          _signal('sensing_storage_failed');
        });
  }

  Future<void> _recordDiagnostic(String code) async {
    if (!_diagnostics.add(code) || _enrollment == null) return;
    await _repository.append(
      StudyEvent.create(
        id: _newId(),
        enrollment: _enrollment!,
        type: EventType.collectionHealth,
        sourceTime: SourceTimestamp.fromDateTime(_now()),
        appVersion: _appVersion,
        payload: {
          'status': 'diagnostic',
          'code': code,
          'state': 'attentionNeeded',
        },
      ),
    );
  }

  void _queueDiagnostic(String code) {
    _writes = _writes.then((_) => _recordDiagnostic(code)).catchError((
      Object error,
      StackTrace stack,
    ) {
      _writeFailure = error;
      _signal('sensing_storage_failed');
    });
  }

  Future<void> _collectUsage() async {
    final usage = _usage;
    if (usage == null) return;
    try {
      await usage.collect();
      _usageError = null;
    } on Object {
      _usageError = 'app_usage_unavailable';
      _queueDiagnostic(_usageError!);
      _signal(_usageError!);
    }
  }

  Future<void> _collectNative() async {
    final native = _native;
    if (native == null) return;
    try {
      await native.collect();
      final sample = native.lastSampleAt;
      if (sample != null &&
          (_lastSample == null || sample.isAfter(_lastSample!))) {
        _lastSample = sample;
      }
    } on Object {
      _queueDiagnostic('native_sensing_unavailable');
    }
    _report();
  }

  bool get _samplesStale {
    final last = _lastSample ?? _runStartedAt;
    if (last == null) return false;
    final threshold = _lastSample == null
        ? const Duration(minutes: 2)
        : const Duration(minutes: 30);
    return _now().toUtc().difference(last) > threshold;
  }

  void _report() {
    if (_closed) return;
    if (_writeFailure != null) {
      _signal('sensing_storage_failed');
      return;
    }
    final nativeCode = _native?.healthCode();
    if (nativeCode != null) {
      _signal(nativeCode);
      return;
    }
    if (_usageError != null) {
      _signal(_usageError!);
      return;
    }
    final sample = _lastSample;
    final stale = _samplesStale;
    _healthController.add(
      CollectionHealth(
        state: stale
            ? CollectionHealthState.attentionNeeded
            : sample == null
            ? CollectionHealthState.notStarted
            : CollectionHealthState.collecting,
        lastSampleAt: sample,
        code: stale
            ? 'sensing_stale'
            : sample == null
            ? 'awaiting_sample'
            : null,
      ),
    );
  }

  void _signal(String code) {
    if (!_closed) {
      _healthController.add(
        CollectionHealth(
          state: CollectionHealthState.attentionNeeded,
          lastSampleAt: _lastSample,
          code: code,
        ),
      );
    }
  }

  void _scheduleTimers() {
    _nativeTimer ??= Timer.periodic(const Duration(minutes: 1), (_) {
      unawaited(_collectNative());
    });
    _usageTimer ??= Timer.periodic(const Duration(minutes: 15), (_) {
      unawaited(_collectUsage());
    });
    _watchdog ??= Timer.periodic(const Duration(minutes: 1), (_) {
      if (!_now().toUtc().isBefore(_end!)) {
        unawaited(
          stop().catchError((Object _, StackTrace _) {
            _signal('sensing_stop_failed');
          }),
        );
        return;
      }
      _report();
    });
    _expiryTimer?.cancel();
    final delay = _end!.difference(_now().toUtc());
    _expiryTimer = Timer(delay.isNegative ? Duration.zero : delay, () {
      unawaited(
        stop().catchError((Object _, StackTrace _) {
          _signal('sensing_stop_failed');
        }),
      );
    });
  }

  void _cancelTimers() {
    _nativeTimer?.cancel();
    _nativeTimer = null;
    _usageTimer?.cancel();
    _usageTimer = null;
    _watchdog?.cancel();
    _watchdog = null;
    _expiryTimer?.cancel();
    _expiryTimer = null;
  }

  @override
  Future<void> flush() async {
    await _lifecycle;
    if (_started && !_paused) await _collectUsage();
    if (_started && !_paused) await _collectNative();
    if (_native?.errorCode == 'native_sensing_unavailable') {
      throw StateError('Native sensing writes could not be flushed');
    }
    await _usage?.flush();
    await _writes;
    if (_writeFailure != null) {
      throw StateError('Sensing writes could not be saved');
    }
  }

  @override
  Future<void> pause() => _exclusive(() async {
    if (!_started) return;
    _accepting = false;
    _runtime.pause();
    _cancelTimers();
    await _native?.stop();
    await _collectUsage();
    await _writes;
    await _runtime.disableBackground();
    _paused = true;
  });
  @override
  Future<void> resume() => _exclusive(() async {
    if (_enrollment != null) await _startRun(_enrollment!);
  });
  @override
  Future<void> stop() => _exclusive(_stopRun);
  Future<void> _stopRun() async {
    _accepting = false;
    _cancelTimers();
    _runtime.pause();
    await _subscription?.cancel();
    _subscription = null;
    try {
      await _native?.stop();
      if (_started) await _collectUsage();
      await _usage?.flush();
      await _writes;
    } finally {
      await _cleanupRuntime();
      if (!_closed) {
        _healthController.add(
          CollectionHealth(
            state: CollectionHealthState.stopped,
            lastSampleAt: _lastSample,
          ),
        );
      }
    }
    if (_writeFailure != null) {
      throw StateError('Sensing writes could not be saved');
    }
  }

  Future<void> _cleanupRuntime() async {
    try {
      try {
        await _native?.stop();
      } finally {
        await _runtime.removeStudies();
      }
    } finally {
      try {
        await _runtime.disableBackground();
      } finally {
        _started = false;
        _paused = false;
        _accepting = false;
        _sensingLease?.close();
        _sensingLease = null;
      }
    }
  }

  @override
  Future<void> dispose() async {
    if (_closed) return;
    await stop();
    _closed = true;
    await _healthController.close();
  }
}
