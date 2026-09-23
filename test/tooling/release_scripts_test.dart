import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('runtime app version matches pubspec release version name', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final mainSource = File('lib/main.dart').readAsStringSync();
    final version = RegExp(
      r'^version:\s*([^+\s]+)\+\d+\s*$',
      multiLine: true,
    ).firstMatch(pubspec)!.group(1);

    expect(mainSource, contains("const appVersion = '$version';"));
  });

  test('Android manifest keeps only the required foreground prerequisites', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();

    expect(
      manifest,
      contains(
        '<uses-permission android:name="android.permission.WAKE_LOCK" />',
      ),
    );
    expect(
      manifest,
      isNot(contains('android.permission.WAKE_LOCK" tools:node="remove"')),
    );
    expect(manifest, contains('android:foregroundServiceType="health"'));
    expect(
      manifest,
      isNot(
        contains('android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS" />'),
      ),
    );
  });

  test('distribution stops before Firebase when app ID is missing', () async {
    final result = await Process.run(
      'bash',
      <String>['scripts/distribute_firebase.sh'],
      environment: <String, String>{
        'FIREBASE_APP_ID': '',
        'FIREBASE_TESTER_GROUP': '',
      },
      includeParentEnvironment: true,
    );

    expect(result.exitCode, isNonZero);
    expect(result.stderr, contains('FIREBASE_APP_ID'));
  });
}
