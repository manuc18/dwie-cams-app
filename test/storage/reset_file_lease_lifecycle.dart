// Run with the Dart VM (spawnUri creates a separate isolate group):
// dart --packages=.dart_tool/package_config.json test/storage/reset_file_lease_lifecycle.dart
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:dwie_cams_app/storage/reset_file_lease.dart';

Future<void> main(List<String> args, Object? message) async {
  if (args.isNotEmpty) {
    final arguments = message! as List<Object>;
    final lease = ResetFileLease.acquire(arguments[1] as String);
    final keepAlive = ReceivePort();
    try {
      if (args.single == 'closed') {
        lease.close();
        lease.close();
      }
      (arguments[0] as SendPort).send('ready');
      await keepAlive.first;
    } finally {
      keepAlive.close();
      lease.close();
    }
    return;
  }

  final directory = await Directory.systemTemp.createTemp(
    'dwie-lease-lifecycle-',
  );
  final lockPath = '${directory.path}/reset.lock';
  try {
    await _scenario(lockPath, closed: false);
    stdout.writeln('PASS: killed isolate group releases its live lease.');
    await _scenario(lockPath, closed: true);
    stdout.writeln(
      'PASS: explicit double close detaches; old group cannot close replacement.',
    );
  } finally {
    await directory.delete(recursive: true);
  }
}

Future<void> _scenario(String lockPath, {required bool closed}) async {
  final ready = ReceivePort();
  final exited = ReceivePort();
  final exitNotification = exited.first;
  final isolate = await Isolate.spawnUri(
    Platform.script,
    [closed ? 'closed' : 'held'],
    <Object>[ready.sendPort, lockPath],
    onExit: exited.sendPort,
  );
  ResetFileLease? replacement;
  try {
    await ready.first.timeout(const Duration(seconds: 10));
    if (closed) {
      replacement = ResetFileLease.acquire(lockPath);
    }
    _expectExcluded(lockPath);
    isolate.kill(priority: Isolate.immediate);
    await exitNotification.timeout(const Duration(seconds: 10));
    if (!closed) {
      // onExit can be delivered just before group teardown finishes. Poll the
      // observable ownership condition with a finite deadline, not a fixed nap.
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (replacement == null) {
        try {
          replacement = ResetFileLease.acquire(lockPath);
        } on StateError {
          if (DateTime.now().isAfter(deadline)) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      }
    }
    _expectExcluded(lockPath);
    replacement!.close();
    replacement.close();
    ResetFileLease.acquire(lockPath).close();
  } finally {
    replacement?.close();
    isolate.kill(priority: Isolate.immediate);
    await exitNotification.timeout(const Duration(seconds: 10));
    ready.close();
    exited.close();
  }
}

void _expectExcluded(String lockPath) {
  try {
    ResetFileLease.acquire(lockPath).close();
  } on StateError {
    return;
  }
  throw StateError('A second live owner acquired the lease.');
}
