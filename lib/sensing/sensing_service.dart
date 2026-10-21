import '../study/study_models.dart';

enum PermissionKind {
  notifications,
  physicalActivity,
  usageAccess,
  batteryOptimization,
}

enum PermissionState { allowed, needsSetup, unavailable }

enum CollectionHealthState { notStarted, collecting, attentionNeeded, stopped }

final class CollectionHealth {
  const CollectionHealth({
    required this.state,
    this.lastSampleAt,
    this.message,
    this.code,
  });

  final CollectionHealthState state;
  final DateTime? lastSampleAt;
  final String? message;
  final String? code;
}

abstract interface class SensingService {
  Stream<CollectionHealth> get health;

  Future<Map<PermissionKind, PermissionState>> permissionStates();

  Future<void> request(PermissionKind permission);

  Future<void> start(Enrollment enrollment);

  Future<void> pause();

  Future<void> resume();

  Future<void> stop();

  Future<void> dispose();
}

abstract interface class SensingFlushService {
  Future<void> flush();
}

abstract interface class AppCategoryLookup {
  Future<String> categoryForPackage(String packageName);
}

typedef SensingIdProvider = String Function();
typedef MeasurementTimestampFactory = SourceTimestamp Function(int micros);

final class CamsMappingResult {
  const CamsMappingResult({required this.events, this.ignoredReason});

  const CamsMappingResult.ignored(String reason)
    : events = const <StudyEvent>[],
      ignoredReason = reason;

  final List<StudyEvent> events;
  final String? ignoredReason;
}

final class CamsMeasurementMapper {
  CamsMeasurementMapper({
    required this.enrollment,
    required this.appVersion,
    required AppCategoryLookup appCategoryLookup,
    required SensingIdProvider newId,
    MeasurementTimestampFactory? timestampForMicros,
  }) : _newId = newId,
       _timestampForMicros =
           timestampForMicros ??
           ((int micros) => SourceTimestamp.fromDateTime(
             DateTime.fromMicrosecondsSinceEpoch(micros, isUtc: true),
           ));

  static const Set<String> _connectivityValues = <String>{
    'bluetooth',
    'wifi',
    'ethernet',
    'mobile',
    'none',
    'vpn',
    'unknown',
  };
  final Enrollment enrollment;
  final String appVersion;
  final SensingIdProvider _newId;
  final MeasurementTimestampFactory _timestampForMicros;

  Future<CamsMappingResult> map(Map<String, Object?> measurement) async {
    final sensorStartTime = measurement['sensorStartTime'];
    final rawData = measurement['data'];
    if (sensorStartTime is! num || rawData is! Map<Object?, Object?>) {
      return const CamsMappingResult.ignored('malformed_measurement');
    }
    final data = rawData.cast<String, Object?>();
    final type = data['__type'];
    if (type is! String) {
      return const CamsMappingResult.ignored('malformed_measurement');
    }
    final timestamp = _timestampForMicros(sensorStartTime.toInt());
    return switch (type) {
      'dk.cachet.carp.screenevent' => _screen(data, timestamp),
      'dk.cachet.carp.batterystate' => _battery(data, timestamp),
      'dk.cachet.carp.stepevent' => _steps(data, timestamp),
      'dk.cachet.carp.heartbeat' => _heartbeat(timestamp),
      'dk.cachet.carp.connectivity' => _connectivity(data, timestamp),
      'dk.cachet.carp.appusage' => const CamsMappingResult.ignored(
        'legacy_app_usage_disabled',
      ),
      'dk.cachet.carp.error' => const CamsMappingResult.ignored(
        'sensor_reported_error',
      ),
      _ => const CamsMappingResult.ignored('unsupported_type'),
    };
  }

  CamsMappingResult _screen(
    Map<String, Object?> data,
    SourceTimestamp timestamp,
  ) {
    final state = switch (data['screenEvent']) {
      'SCREEN_ON' => 'on',
      'SCREEN_OFF' => 'off',
      'SCREEN_UNLOCKED' => 'unlocked',
      _ => null,
    };
    return state == null
        ? const CamsMappingResult.ignored('malformed_measurement')
        : _single(EventType.screen, timestamp, <String, Object?>{
            'state': state,
          });
  }

  CamsMappingResult _battery(
    Map<String, Object?> data,
    SourceTimestamp timestamp,
  ) {
    final level = data['batteryLevel'];
    final status = data['batteryStatus'];
    if (level is! num ||
        !level.isFinite ||
        level < 0 ||
        level > 100 ||
        status is! String ||
        !const {
          'full',
          'charging',
          'discharging',
          'connectedNotCharging',
          'unknown',
        }.contains(status)) {
      return const CamsMappingResult.ignored('malformed_measurement');
    }
    return _single(EventType.battery, timestamp, <String, Object?>{
      'level_percent': level.toInt().clamp(0, 100),
      'charging_state': status,
    });
  }

  CamsMappingResult _steps(
    Map<String, Object?> data,
    SourceTimestamp timestamp,
  ) {
    final steps = data['steps'];
    if (steps is! num || !steps.isFinite || steps < 0) {
      return const CamsMappingResult.ignored('malformed_measurement');
    }
    return _single(EventType.steps, timestamp, <String, Object?>{
      'steps_since_reboot': steps.toInt(),
    });
  }

  CamsMappingResult _heartbeat(SourceTimestamp timestamp) => _single(
    EventType.collectionHealth,
    timestamp,
    const <String, Object?>{'status': 'heartbeat'},
  );

  CamsMappingResult _connectivity(
    Map<String, Object?> data,
    SourceTimestamp timestamp,
  ) {
    final rawStatuses = data['connectivityStatus'];
    if (rawStatuses is! List<Object?>) {
      return const CamsMappingResult.ignored('malformed_measurement');
    }
    final statuses = rawStatuses
        .whereType<String>()
        .where(_connectivityValues.contains)
        .toList(growable: false);
    return _single(EventType.connectivity, timestamp, <String, Object?>{
      'transports': statuses,
    });
  }

  CamsMappingResult _single(
    EventType type,
    SourceTimestamp timestamp,
    Map<String, Object?> payload,
  ) =>
      CamsMappingResult(events: <StudyEvent>[_event(type, timestamp, payload)]);

  StudyEvent _event(
    EventType type,
    SourceTimestamp timestamp,
    Map<String, Object?> payload,
  ) => StudyEvent.create(
    id: _newId(),
    enrollment: enrollment,
    type: type,
    sourceTime: timestamp,
    appVersion: appVersion,
    payload: payload,
  );
}

final class FakeSensingService implements SensingService {
  FakeSensingService({
    Map<PermissionKind, PermissionState>? permissions,
    this.currentHealth = const CollectionHealth(
      state: CollectionHealthState.notStarted,
    ),
  }) : permissions =
           permissions ??
           <PermissionKind, PermissionState>{
             for (final kind in PermissionKind.values)
               kind: PermissionState.allowed,
           };

  final Map<PermissionKind, PermissionState> permissions;
  CollectionHealth currentHealth;
  final List<PermissionKind> requestedPermissions = <PermissionKind>[];
  bool isStarted = false;

  @override
  Stream<CollectionHealth> get health =>
      Stream<CollectionHealth>.value(currentHealth);

  @override
  Future<Map<PermissionKind, PermissionState>> permissionStates() async =>
      Map<PermissionKind, PermissionState>.unmodifiable(permissions);

  @override
  Future<void> request(PermissionKind permission) async {
    requestedPermissions.add(permission);
  }

  @override
  Future<void> start(Enrollment enrollment) async {
    isStarted = true;
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}

  @override
  Future<void> stop() async {
    isStarted = false;
  }

  @override
  Future<void> dispose() => stop();
}
