import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as path;

import '../storage/reset_file_lease.dart';

final class PendingFinalArchive {
  const PendingFinalArchive({
    required this.deploymentId,
    required this.endpoint,
    required this.file,
    this.sha256,
    this.size,
    this.receivedAt,
    this.recordCount,
  });
  final String deploymentId;
  final Uri endpoint;
  final File file;
  final String? sha256;
  final int? size;
  final DateTime? receivedAt;
  final int? recordCount;
  bool get ready => sha256 != null && size != null;
}

/// Ciphertext and its durable intent survive database archival/re-enrollment.
/// All mutations own the database reset lease. Files are never auto-deleted.
final class FinalArchiveOutbox {
  FinalArchiveOutbox({
    required this.directory,
    required this.leasePath,
    required this.sensingLeasePath,
  });
  factory FinalArchiveOutbox.forDatabase(String databasePath) =>
      FinalArchiveOutbox(
        directory: Directory(
          path.join(path.dirname(databasePath), 'final_archives'),
        ),
        leasePath: '$databasePath.reset.lock',
        sensingLeasePath: '$databasePath.sensing.lock',
      );
  final Directory directory;
  final String leasePath;
  final String sensingLeasePath;

  ResetFileLease _acquire(String file) {
    try {
      return ResetFileLease.acquire(file);
    } on StateError {
      throw const FinalArchiveBusyException();
    }
  }

  ResetFileLease acquire() => _acquire(leasePath);
  ResetFileLease acquireIdleSensing() => _acquire(sensingLeasePath);
  String _token(String deploymentId) =>
      base64Url.encode(utf8.encode(deploymentId)).replaceAll('=', '');
  Directory deploymentDirectory(String deploymentId) =>
      Directory(path.join(directory.path, _token(deploymentId)));
  File _metadata(String deploymentId) =>
      File(path.join(deploymentDirectory(deploymentId).path, 'state.json'));
  File ciphertextFile(String deploymentId) =>
      File(path.join(deploymentDirectory(deploymentId).path, 'archive.dwie'));
  Directory stagingDirectory(String deploymentId) =>
      Directory(path.join(deploymentDirectory(deploymentId).path, 'staging'));

  Future<PendingFinalArchive?> load(String deploymentId) async {
    final file = _metadata(deploymentId);
    if (!await file.exists()) return null;
    final value = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    if (value['deploymentId'] != deploymentId) {
      throw const FormatException('Archive identity mismatch');
    }
    return PendingFinalArchive(
      deploymentId: deploymentId,
      endpoint: Uri.parse(value['endpoint'] as String),
      file: ciphertextFile(deploymentId),
      sha256: value['sha256'] as String?,
      size: value['size'] as int?,
      recordCount: value['recordCount'] as int?,
      receivedAt: value['receivedAt'] == null
          ? null
          : DateTime.parse(value['receivedAt'] as String),
    );
  }

  Future<void> write(PendingFinalArchive item) async {
    await deploymentDirectory(item.deploymentId).create(recursive: true);
    final file = _metadata(item.deploymentId);
    final temporary = File('${file.path}.partial');
    await temporary.writeAsString(
      jsonEncode({
        'deploymentId': item.deploymentId,
        'endpoint': item.endpoint.toString(),
        'sha256': item.sha256,
        'size': item.size,
        'receivedAt': item.receivedAt?.toUtc().toIso8601String(),
        'recordCount': item.recordCount,
      }),
      flush: true,
    );
    await temporary.rename(file.path);
  }

  /// Called while reset already owns the lease; malformed state fails closed.
  Future<void> ensureNoPending() async {
    if (!await directory.exists()) return;
    await for (final entity in directory.list()) {
      if (entity is! Directory) continue;
      final state = File(path.join(entity.path, 'state.json'));
      if (!await state.exists()) throw const PendingFinalArchiveException();
      final value =
          jsonDecode(await state.readAsString()) as Map<String, dynamic>;
      if (value['receivedAt'] == null) {
        throw const PendingFinalArchiveException();
      }
    }
  }

  Future<void> verifyBytes(PendingFinalArchive item) async {
    if (!item.ready ||
        await item.file.length() != item.size ||
        await digest(item.file) != item.sha256) {
      throw const FormatException(
        'Queued ciphertext failed integrity verification',
      );
    }
  }

  static Future<String> digest(File file) async {
    final sink = Sha256().newHashSink();
    await for (final chunk in file.openRead()) {
      sink.add(chunk);
    }
    sink.close();
    final hash = await sink.hash();
    return hash.bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
  }
}

final class FinalArchiveBusyException implements Exception {
  const FinalArchiveBusyException();
}

final class PendingFinalArchiveException implements Exception {
  const PendingFinalArchiveException();
  @override
  String toString() =>
      'Final archive is awaiting server confirmation or needs researcher attention. Local study data is safe; connect and sync before resetting.';
}
