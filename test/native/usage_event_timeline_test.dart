import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'native foreground timeline clips windows and closes gaps without double counting',
    () async {
      final directory = await Directory.systemTemp.createTemp('dwie-timeline-');
      addTearDown(() => directory.delete(recursive: true));
      final compile = await Process.run('javac', <String>[
        '-d',
        directory.path,
        'android/app/src/main/java/org/dwie/research/dwie_cams_app/UsageEventTimeline.java',
        'test/native/UsageEventTimelineTest.java',
      ]);
      expect(
        compile.exitCode,
        0,
        reason: '${compile.stdout}\n${compile.stderr}',
      );
      final run = await Process.run('java', <String>[
        '-cp',
        directory.path,
        'org.dwie.research.dwie_cams_app.UsageEventTimelineTest',
      ]);
      expect(run.exitCode, 0, reason: '${run.stdout}\n${run.stderr}');
      expect(run.stdout, contains('17 native interval scenarios passed'));
    },
  );
  final properties = File('android/local.properties');
  final sdkProperty = properties.existsSync()
      ? RegExp(
          r'^sdk\.dir=(.+)$',
          multiLine: true,
        ).firstMatch(properties.readAsStringSync())?.group(1)?.trim()
      : null;
  final sdkRoot =
      Platform.environment['ANDROID_HOME'] ??
      Platform.environment['ANDROID_SDK_ROOT'] ??
      sdkProperty;
  final sdkJar = sdkRoot == null
      ? null
      : File('$sdkRoot/platforms/android-37/android.jar');
  test(
    'protected screen broadcasts accept privileged system unlock delivery only',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'dwie-screen-policy-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final compile = await Process.run('javac', [
        '-cp',
        sdkJar!.path,
        '-d',
        directory.path,
        'android/app/src/main/java/org/dwie/research/dwie_cams_app/ScreenBroadcastPolicy.java',
        'test/native/ScreenBroadcastPolicyTest.java',
      ]);
      expect(
        compile.exitCode,
        0,
        reason: '${compile.stdout} ${compile.stderr}',
      );
      final run = await Process.run('java', [
        '-cp',
        directory.path,
        'org.dwie.research.dwie_cams_app.ScreenBroadcastPolicyTest',
      ]);
      expect(run.exitCode, 0, reason: '${run.stdout} ${run.stderr}');
    },
    skip: sdkJar?.existsSync() != true ? 'Android SDK 37 unavailable' : false,
  );
  test(
    'Android adapter maps SDK named events to normalized timeline kinds',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'dwie-sdk-contract-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final compile = await Process.run('javac', <String>[
        '-cp',
        sdkJar!.path,
        '-d',
        directory.path,
        'android/app/src/main/java/org/dwie/research/dwie_cams_app/UsageEventTimeline.java',
        'android/app/src/main/java/org/dwie/research/dwie_cams_app/UsageAndroidEventAdapter.java',
        'test/native/UsageAndroidSdkContractTest.java',
      ]);
      expect(
        compile.exitCode,
        0,
        reason: '${compile.stdout}\n${compile.stderr}',
      );
      final run = await Process.run('java', <String>[
        '-cp',
        directory.path,
        'org.dwie.research.dwie_cams_app.UsageAndroidSdkContractTest',
      ]);
      expect(run.exitCode, 0, reason: '${run.stdout}\n${run.stderr}');
      expect(run.stdout, contains('8 Android SDK adapter mappings passed'));
    },
    skip: sdkJar?.existsSync() != true ? 'Android SDK 37 unavailable' : false,
  );
}
