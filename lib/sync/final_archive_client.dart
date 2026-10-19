import 'dart:convert';
import 'dart:io';

import 'final_archive_outbox.dart';
import 'pairing_store.dart';
import 'status_client.dart';

final class FinalArchiveReceipt {
  const FinalArchiveReceipt({
    required this.deploymentId,
    required this.sha256,
    required this.size,
    required this.receivedAt,
    required this.version,
  });
  final String deploymentId;
  final String sha256;
  final int size;
  final DateTime receivedAt;
  final int version;
}

class FinalArchiveClient {
  FinalArchiveClient({
    required this.endpoint,
    bool allowInsecureLocalhost = false,
    this.timeout = const Duration(minutes: 2),
  }) {
    // Apply the same HTTPS/loopback-only synthetic boundary as status sync.
    StatusClient(
      endpoint: endpoint,
      allowInsecureLocalhost: allowInsecureLocalhost,
    );
  }
  final Uri endpoint;
  final Duration timeout;
  Future<FinalArchiveReceipt> put(
    PairingState pairing,
    PendingFinalArchive item,
  ) async {
    if (pairing.endpoint != endpoint ||
        item.endpoint != endpoint ||
        pairing.deploymentId != item.deploymentId ||
        !item.ready) {
      throw const StatusUploadException(retryable: false);
    }
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      return await _put(client, pairing, item).timeout(timeout);
    } on StatusUploadException {
      rethrow;
    } on FormatException {
      throw const StatusUploadException(retryable: false);
    } on Object {
      throw const StatusUploadException(retryable: true);
    } finally {
      client.close(force: true);
    }
  }

  Future<FinalArchiveReceipt> _put(
    HttpClient client,
    PairingState pairing,
    PendingFinalArchive item,
  ) async {
    final base = endpoint.path.replaceFirst(RegExp(r'/$'), '');
    final request = await client.putUrl(
      endpoint.replace(
        path:
            '$base/v1/deployments/${Uri.encodeComponent(item.deploymentId)}/archives/${item.sha256}',
      ),
    );
    request.followRedirects = false;
    request.headers.set(
      HttpHeaders.contentTypeHeader,
      'application/octet-stream',
    );
    request.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer ${pairing.token}',
    );
    request.contentLength = item.size!;
    await request.addStream(item.file.openRead());
    final response = await request.close();
    if (response.statusCode != 200) {
      throw StatusUploadException(
        retryable:
            response.statusCode == 408 ||
            response.statusCode == 429 ||
            response.statusCode >= 500,
      );
    }
    final bytes = <int>[];
    await for (final chunk in response) {
      bytes.addAll(chunk);
      if (bytes.length > 8192) {
        throw const FormatException('Oversized archive receipt');
      }
    }
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map<String, dynamic> ||
        data.length != 5 ||
        data['deploymentId'] != item.deploymentId ||
        data['sha256'] != item.sha256 ||
        data['size'] != item.size ||
        data['receivedAt'] is! String ||
        data['version'] != 1) {
      throw const FormatException('Mismatched archive receipt');
    }
    final time = DateTime.tryParse(data['receivedAt'] as String);
    if (time == null || !time.isUtc) {
      throw const FormatException('Invalid archive receipt time');
    }
    return FinalArchiveReceipt(
      deploymentId: item.deploymentId,
      sha256: item.sha256!,
      size: item.size!,
      receivedAt: time,
      version: 1,
    );
  }
}
