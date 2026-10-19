import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../study/study_models.dart';
import 'pairing_store.dart';

class PairingClient {
  PairingClient({
    required this.endpoint,
    required this.store,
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
      throw ArgumentError('Pairing requires an HTTPS endpoint.');
    }
  }

  final Uri endpoint;
  final PairingStore store;
  final Duration timeout;

  Future<PairingState> pair({
    required String code,
    required Enrollment enrollment,
  }) async {
    if (code.trim().isEmpty || code.trim().length > 128) {
      throw const PairingException(
        'Enter the one-time code from the researcher dashboard.',
      );
    }
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final state = await _exchange(
        client,
        code.trim(),
        enrollment,
      ).timeout(timeout);
      try {
        await store.save(state);
      } on Object {
        throw const PairingException(
          'Pairing reached the server but could not be saved securely. '
          'Revoke this phone in the dashboard and issue a new code before retrying.',
        );
      }
      return state;
    } on PairingException {
      rethrow;
    } on Object {
      throw const PairingException(
        'Pairing could not be confirmed. Check the connection and dashboard. '
        'If the code was used, revoke this phone and issue a new code. Local study data is safe.',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<PairingState> _exchange(
    HttpClient client,
    String code,
    Enrollment enrollment,
  ) async {
    final base = endpoint.path.replaceFirst(RegExp(r'/$'), '');
    final request = await client.postUrl(
      endpoint.replace(path: '$base/v1/pairings'),
    );
    request.followRedirects = false;
    request.headers.contentType = ContentType.json;
    request.write(
      jsonEncode({
        'code': code,
        'participant_id': enrollment.participantId,
        'lab_date': _calendarDate(enrollment.labDate),
        'deployment_id': enrollment.deploymentId,
      }),
    );
    final response = await request.close();
    if (response.statusCode != 201) {
      throw PairingException(switch (response.statusCode) {
        400 || 401 || 403 || 409 =>
          'Pairing was rejected. Check the participant ID and lab date, '
              'then request a fresh code. For a revoked phone, use a new code for this same deployment.',
        429 => 'Too many pairing attempts. Wait a minute and try again.',
        _ =>
          'The pairing service is unavailable. Check the connection and try again.',
      });
    }
    final bytes = <int>[];
    await for (final chunk in response) {
      bytes.addAll(chunk);
      if (bytes.length > 8192) {
        throw const FormatException('Oversized pairing response');
      }
    }
    final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final token = data['token'];
    if (data['deployment_id'] != enrollment.deploymentId ||
        data['participant_id'] != enrollment.participantId ||
        data['lab_date'] != _calendarDate(enrollment.labDate) ||
        token is! String ||
        token.isEmpty ||
        token.length > 4096) {
      throw const PairingException(
        'The pairing response did not match this enrollment. '
        'Check the dashboard before retrying. Local study data is safe.',
      );
    }
    return PairingState(
      endpoint: endpoint,
      deploymentId: enrollment.deploymentId,
      token: token,
    );
  }
}

final class PairingException implements Exception {
  const PairingException(this.message);
  final String message;
  @override
  String toString() => message;
}

String _calendarDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
