import 'package:flutter/services.dart';

import 'sensing_service.dart';

final class AndroidStudyBridge implements AppCategoryLookup {
  AndroidStudyBridge({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('org.dwie.research/study');

  final MethodChannel _channel;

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
