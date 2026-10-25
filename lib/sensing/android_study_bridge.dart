import 'package:flutter/services.dart';

import 'sensing_service.dart';
import 'native_sensing_collector.dart';

final class AndroidStudyBridge
    implements AppCategoryLookup, NativeSensingSource {
  AndroidStudyBridge({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('org.dwie.research/study');

  final MethodChannel _channel;

  @override
  Future<void> startMonitor(
    String deploymentId,
    DateTime start,
    DateTime end,
  ) => _channel.invokeMethod<void>('startSensingMonitor', {
    'deployment_id': deploymentId,
    'start_ms': (start.microsecondsSinceEpoch + 999) ~/ 1000,
    'end_ms': end.millisecondsSinceEpoch,
  });
  @override
  Future<Map<String, Object?>> readMonitor() async {
    final result = await _channel.invokeMapMethod<String, Object?>(
      'readSensingMonitor',
    );
    if (result == null) throw StateError('Native sensing unavailable');
    return result;
  }

  @override
  Future<void> acknowledgeMonitor(String run, int sequence) =>
      _channel.invokeMethod<void>('ackSensingMonitor', {
        'run_id': run,
        'sequence': sequence,
      });
  @override
  Future<void> stopMonitor() =>
      _channel.invokeMethod<void>('stopSensingMonitor');

  Future<Map<String, Object?>> readAppUsage({
    required DateTime start,
    required DateTime end,
    required DateTime consentStart,
  }) async {
    final result = await _channel
        .invokeMapMethod<String, Object?>('readAppUsage', <String, Object?>{
          'start_ms': start.millisecondsSinceEpoch,
          'end_ms': end.millisecondsSinceEpoch,
          'consent_start_ms': consentStart.millisecondsSinceEpoch,
        });
    if (result == null) {
      throw PlatformException(code: 'usage_query_failed');
    }
    return result;
  }

  Future<bool> hasUsageAccess() async =>
      await _channel.invokeMethod<bool>('hasUsageAccess') ?? false;

  Future<void> openUsageAccessSettings() =>
      _channel.invokeMethod<void>('openUsageAccessSettings');

  Future<bool> isIgnoringBatteryOptimizations() async =>
      await _channel.invokeMethod<bool>('isIgnoringBatteryOptimizations') ??
      false;

  Future<void> openBatteryOptimizationSettings() =>
      _channel.invokeMethod<void>('openBatteryOptimizationSettings');

  @override
  Future<String> categoryForPackage(String packageName) async =>
      await _channel.invokeMethod<String>('applicationCategory', packageName) ??
      'other';
}
