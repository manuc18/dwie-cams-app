import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:dwie_cams_app/app/app_runtime.dart';

void main() {
  test(
    'release artifact verifier rejects stale APKs and invalid identities',
    () async {
      final result = await Process.run('python3', <String>[
        '-m',
        'unittest',
        'discover',
        '-s',
        'test/tooling',
        '-p',
        '*_test.py',
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    },
  );

  test('runtime app version uses the installed package version', () async {
    PackageInfo.setMockInitialValues(
      appName: 'DWIE Study',
      packageName: 'org.dwie.research.dwie_cams_app',
      version: '9.8.7',
      buildNumber: '42',
      buildSignature: 'synthetic',
    );
    expect(await loadRuntimeAppVersion(), '9.8.7');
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

  test('release refuses an absent status-only mode before building', () async {
    final result = await Process.run(
      'bash',
      <String>['scripts/build_android_release.sh'],
      environment: <String, String>{
        'DWIE_SYNC_MODE': '',
        'DWIE_SYNC_ENDPOINT': 'https://dwie-research-dashboard.vercel.app',
      },
      includeParentEnvironment: true,
    );

    expect(result.exitCode, 2);
    expect(result.stderr, contains('DWIE_SYNC_MODE'));
  });

  test('release refuses an absent endpoint before building', () async {
    final result = await Process.run(
      'bash',
      <String>['scripts/build_android_release.sh'],
      environment: <String, String>{
        'DWIE_SYNC_MODE': 'status-only',
        'DWIE_SYNC_ENDPOINT': '',
      },
      includeParentEnvironment: true,
    );

    expect(result.exitCode, 2);
    expect(result.stderr, contains('DWIE_SYNC_ENDPOINT'));
  });

  test('release refuses a non-HTTPS endpoint before building', () async {
    final result = await Process.run(
      'bash',
      <String>['scripts/build_android_release.sh'],
      environment: <String, String>{
        'DWIE_SYNC_MODE': 'status-only',
        'DWIE_SYNC_ENDPOINT': 'http://example.invalid',
      },
      includeParentEnvironment: true,
    );

    expect(result.exitCode, 2);
    expect(result.stderr, contains('DWIE_SYNC_ENDPOINT'));
  });
}
