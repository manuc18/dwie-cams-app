import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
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
