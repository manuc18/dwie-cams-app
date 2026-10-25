import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'native queue retains records until ack, bounds consent and reports overflow',
    () async {
      final dir = await Directory.systemTemp.createTemp('dwie-buffer-');
      addTearDown(() => dir.delete(recursive: true));
      final compile = await Process.run('javac', [
        '-d',
        dir.path,
        'android/app/src/main/java/org/dwie/research/dwie_cams_app/NativeSensingBuffer.java',
        'test/native/NativeSensingBufferTest.java',
      ]);
      expect(
        compile.exitCode,
        0,
        reason: '${compile.stdout} ${compile.stderr}',
      );
      final run = await Process.run('java', [
        '-cp',
        dir.path,
        'org.dwie.research.dwie_cams_app.NativeSensingBufferTest',
      ]);
      expect(run.exitCode, 0, reason: '${run.stdout} ${run.stderr}');
    },
  );
}
