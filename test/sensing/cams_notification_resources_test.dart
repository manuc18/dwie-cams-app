import 'dart:io';

import 'package:carp_mobile_sensing/carp_mobile_sensing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'CAMS notification initialization resolves a shipped Android icon',
    () async {
      // CAMS configures its notification manager even when app-task notifications
      // are disabled. Keep the real manager/plugin and replace only Android IPC.
      // Android's plugin resolves a bare icon name in drawable, not mipmap.
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const permissions = MethodChannel(
        'flutter.baseflow.com/permissions/methods',
      );
      const notifications = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        messenger.setMockMethodCallHandler(permissions, null);
        messenger.setMockMethodCallHandler(notifications, null);
      });
      messenger.setMockMethodCallHandler(permissions, (call) async {
        if (call.method == 'requestPermissions') {
          return <int, int>{
            for (final permission in call.arguments as List)
              permission as int: 1,
          };
        }
        throw MissingPluginException(call.method);
      });
      messenger.setMockMethodCallHandler(notifications, (call) async {
        if (call.method != 'initialize') {
          throw MissingPluginException(call.method);
        }
        final icon = (call.arguments as Map)['defaultIcon'] as String;
        final resource = RegExp(
          r'^@(?:(?:\w+):)?(\w+)/(\w+)$',
        ).firstMatch(icon);
        final type = resource?.group(1) ?? 'drawable';
        final name = resource?.group(2) ?? icon;
        final exists = Directory('android/app/src/main/res')
            .listSync()
            .whereType<Directory>()
            .where(
              (directory) =>
                  directory.path.split('/').last.split('-').first == type,
            )
            .expand((directory) => directory.listSync().whereType<File>())
            .any((file) => file.path.split('/').last.split('.').first == name);
        if (!exists) {
          throw PlatformException(
            code: 'invalid_icon',
            message: 'Missing $type/$name',
          );
        }
        return true;
      });

      await expectLater(
        FlutterLocalNotificationManager().configure(),
        completes,
      );
    },
  );
}
