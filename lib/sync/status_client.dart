import 'dart:convert';
import 'dart:io';

import 'pairing_store.dart';
import 'status_outbox.dart';

final class StatusAcknowledgment {
  const StatusAcknowledgment(this.revision, this.receivedAt);
  final int revision;
  final DateTime receivedAt;
}

final class StatusUploadException implements Exception {
  const StatusUploadException({required this.retryable});
  final bool retryable;
}

class StatusClient {
  StatusClient({
    required this.endpoint,
    bool allowInsecureLocalhost = false,
    this.timeout = const Duration(seconds: 20),
  }) {
    final local = {'localhost', '127.0.0.1', '::1'}.contains(endpoint.host);
    if (endpoint.host.isEmpty ||
        endpoint.userInfo.isNotEmpty ||
        endpoint.hasQuery ||
        endpoint.hasFragment ||
        (endpoint.scheme != 'https' &&
            !(allowInsecureLocalhost && local && endpoint.scheme == 'http'))) {
      throw ArgumentError('Status sync requires an HTTPS endpoint.');
    }
  }
  final Uri endpoint;
  final Duration timeout;

  Future<StatusAcknowledgment> put(
    PairingState pairing,
    PendingStatus status,
  ) async {
    if (pairing.endpoint != endpoint ||
        pairing.deploymentId != status.deploymentId) {
      throw const StatusUploadException(retryable: false);
    }
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      return await _put(client, pairing, status).timeout(timeout);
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

  Future<StatusAcknowledgment> _put(
    HttpClient client,
    PairingState pairing,
    PendingStatus status,
  ) async {
    final base = endpoint.path.replaceFirst(RegExp(r'/$'), '');
    final request = await client.putUrl(
      endpoint.replace(
        path: '$base/v1/deployments/${status.deploymentId}/status',
      ),
    );
    request.followRedirects = false;
    request.headers.contentType = ContentType.json;
    request.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer ${pairing.token}',
    );
    request.write(status.payload);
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
        throw const FormatException('Oversized acknowledgment');
      }
    }
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map<String, dynamic> ||
        data.length != 2 ||
        data['acknowledged_revision'] is! int ||
        data['acknowledged_revision'] != status.revision ||
        data['received_at'] is! String) {
      throw const FormatException('Mismatched acknowledgment');
    }
    final receivedAt = DateTime.tryParse(data['received_at'] as String);
    if (receivedAt == null || !receivedAt.isUtc) {
      throw const FormatException('Invalid receipt time');
    }
    return StatusAcknowledgment(status.revision, receivedAt);
  }
}
