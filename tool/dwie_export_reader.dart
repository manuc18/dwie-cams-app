import 'dart:async';
import 'dart:io';

import 'package:dwie_cams_app/export/study_export_service.dart';

typedef PasswordReader = Future<String> Function();

Future<int> runReader(
  List<String> args, {
  required PasswordReader readPassword,
  required IOSink out,
  required IOSink err,
}) async {
  if (args.contains('--help') || args.contains('-h')) {
    out.writeln(_usage);
    return 0;
  }
  String? input;
  String? output;
  for (var index = 0; index < args.length; index++) {
    final argument = args[index];
    if (argument == '--input' && index + 1 < args.length) {
      input = args[++index];
    } else if (argument == '--output' && index + 1 < args.length) {
      output = args[++index];
    } else {
      err.writeln('Unknown or incomplete argument: $argument');
      return 64;
    }
  }
  if (input == null || output == null) {
    err.writeln('--input and --output are required.');
    err.writeln(_usage);
    return 64;
  }

  try {
    final password = await readPassword();
    final inputFile = File(input);
    if (!await inputFile.exists()) {
      err.writeln('Export file not found: $input');
      return 66;
    }
    final service = StudyExportService(exportDirectory: inputFile.parent);
    final directory = await service.extractVerifiedExport(
      inputPath: inputFile.path,
      outputDirectory: Directory(output),
      password: password,
    );
    out.writeln('Verified DWIE data extracted to: ${directory.absolute.path}');
    out.writeln('Open tables/ema.csv first for questionnaire responses.');
    return 0;
  } on InvalidExportPasswordException {
    err.writeln('The study export passphrase is incorrect.');
    return 65;
  } on CorruptExportException {
    err.writeln('The export is damaged or failed integrity verification.');
    return 65;
  } on ExportDestinationException {
    err.writeln('The output directory already exists. Choose a new folder.');
    return 73;
  } on FileSystemException catch (error) {
    err.writeln('Could not write the readable export: ${error.message}');
    return 74;
  }
}

Future<void> main(List<String> args) async {
  final result = await runReader(
    args,
    readPassword: () async {
      stderr.write('Study export passphrase: ');
      final previousEchoMode = stdin.echoMode;
      try {
        stdin.echoMode = false;
        final value = stdin.readLineSync() ?? '';
        stderr.writeln();
        return value;
      } finally {
        stdin.echoMode = previousEchoMode;
      }
    },
    out: stdout,
    err: stderr,
  );
  exitCode = result;
}

const _usage = '''
DWIE encrypted export reader

Usage:
  dart run tool/dwie_export_reader.dart --input study.dwie --output readable_data
''';
