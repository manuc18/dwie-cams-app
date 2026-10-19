import 'dart:convert';

import '../storage/secure_key_store.dart';

final class PairingState {
  const PairingState({
    required this.endpoint,
    required this.deploymentId,
    required this.token,
  });
  final Uri endpoint;
  final String deploymentId;
  final String token;
}

/// One atomic secure-storage value; never written to study events or exports.
final class PairingStore {
  PairingStore(this._store);
  static const _key = 'dwie_remote_pairing_v1';
  final SecureKeyStore _store;

  Future<PairingState?> load() async {
    final value = await _store.read(_key);
    if (value == null) return null;
    final json = jsonDecode(value) as Map<String, dynamic>;
    return PairingState(
      endpoint: Uri.parse(json['endpoint'] as String),
      deploymentId: json['deployment_id'] as String,
      token: json['token'] as String,
    );
  }

  Future<void> save(PairingState state) => _store.write(
    _key,
    jsonEncode({
      'endpoint': state.endpoint.toString(),
      'deployment_id': state.deploymentId,
      'token': state.token,
    }),
  );

  Future<void> clear() => _store.delete(_key);
}
