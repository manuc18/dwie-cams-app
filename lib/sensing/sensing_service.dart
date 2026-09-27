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
  }) : _appCategoryLookup = appCategoryLookup,
       _newId = newId,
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
  static const Set<String> _appCategories = <String>{
    'game',
    'audio',
    'video',
    'image',
    'social',
    'news',
    'maps',
    'productivity',
    'other',
  };

  final Enrollment enrollment;
  final String appVersion;
  final AppCategoryLookup _appCategoryLookup;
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
      'dk.cachet.carp.appusage' => await _appUsage(data, timestamp),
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
    if (level is! num || status is! String) {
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
    if (steps is! num) {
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

  Future<CamsMappingResult> _appUsage(
    Map<String, Object?> data,
    SourceTimestamp timestamp,
  ) async {
    final rawUsage = data['usage'];
    final intervalStart = _utcDateTime(data['start']);
    final intervalEnd = _utcDateTime(data['end']);
    if (rawUsage is! Map<Object?, Object?> ||
        intervalStart == null ||
        intervalEnd == null ||
        !intervalEnd.isAfter(intervalStart)) {
      return const CamsMappingResult.ignored('malformed_measurement');
    }
    final secondsByCategory = <String, int>{};
    for (final entry in rawUsage.entries) {
      if (entry.key is! String || entry.value is! Map<Object?, Object?>) {
        continue;
      }
      final info = (entry.value! as Map<Object?, Object?>)
          .cast<String, Object?>();
      final duration = info['usage'];
      if (duration is! num || duration <= 0) {
        continue;
      }
      final durationSeconds =
          duration.toInt() ~/ Duration.microsecondsPerSecond;
      if (durationSeconds <= 0) continue;
      final packageName = info['packageName'] is String
          ? info['packageName']! as String
          : entry.key! as String;
      final rawCategory = await _appCategoryLookup.categoryForPackage(
        packageName,
      );
      final category = _appCategories.contains(rawCategory)
          ? rawCategory
          : 'other';
      secondsByCategory.update(
        category,
        (int value) => value + durationSeconds,
        ifAbsent: () => durationSeconds,
      );
    }
    final categories = secondsByCategory.keys.toList()..sort();
    return CamsMappingResult(
      events: List<StudyEvent>.unmodifiable(
        categories.map(
          (String category) =>
              _event(EventType.appUsage, timestamp, <String, Object?>{
                'category': category,
                'duration_seconds': secondsByCategory[category],
                'interval_start': intervalStart.toIso8601String(),
                'interval_end': intervalEnd.toIso8601String(),
                'interval_key':
                    '${intervalStart.microsecondsSinceEpoch}:'
                    '${intervalEnd.microsecondsSinceEpoch}:$category',
              }),
        ),
      ),
    );
  }

  DateTime? _utcDateTime(Object? value) {
    if (value is! String) return null;
    try {
      return DateTime.parse(value).toUtc();
    } on FormatException {
      return null;
    }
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
