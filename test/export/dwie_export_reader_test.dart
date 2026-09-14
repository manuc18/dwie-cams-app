import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/dwie_export_reader.dart';

void main() {
  test(
    'reader reports required arguments without touching the filesystem',
    () async {
      final out = _StringSink();
      final err = _StringSink();

      final exitCode = await runReader(
        const <String>[],
        readPassword: () async => 'unused',
        out: out,
        err: err,
      );

      expect(exitCode, 64);
      expect(err.value, contains('--input and --output are required'));
    },
  );

  test('reader help is available without requesting a password', () async {
    var passwordRequested = false;
    final out = _StringSink();

    final exitCode = await runReader(
      const <String>['--help'],
      readPassword: () async {
        passwordRequested = true;
        return 'unused';
      },
      out: out,
      err: _StringSink(),
    );

    expect(exitCode, 0);
    expect(passwordRequested, isFalse);
    expect(out.value, contains('DWIE encrypted export reader'));
  });
}

final class _StringSink implements IOSink {
  final StringBuffer _buffer = StringBuffer();

  String get value => _buffer.toString();

  @override
  void write(Object? object) => _buffer.write(object);

  @override
  void writeln([Object? object = '']) => _buffer.writeln(object);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
