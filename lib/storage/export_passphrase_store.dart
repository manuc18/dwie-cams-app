import 'dart:convert';
import 'secure_key_store.dart';

abstract interface class ExportPassphraseStore {
  Future<String?> load();

  Future<void> save(String passphrase);

  Future<void> clear();

  Future<String?> loadForDeployment(String deploymentId);
  Future<void> saveForDeployment(String deploymentId, String passphrase);
}

final class SecureExportPassphraseStore implements ExportPassphraseStore {
  SecureExportPassphraseStore(this._keys);

  static const _storageKey = 'dwie_export_passphrase_v1';
  static const _deploymentKey = 'dwie_deployment_export_passphrases_v1';
  final SecureKeyStore _keys;

  @override
  Future<String?> load() => _keys.read(_storageKey);

  @override
  Future<void> save(String passphrase) async {
    validateStudyExportPassphrase(passphrase);
    await _keys.write(_storageKey, passphrase);
  }

  @override
  Future<void> clear() async {
    await _keys.delete(_storageKey);
    await _keys.delete(_deploymentKey);
  }

  Future<Map<String, dynamic>> _bindings() async {
    final value = await _keys.read(_deploymentKey);
    return value == null ? {} : jsonDecode(value) as Map<String, dynamic>;
  }

  @override
  Future<String?> loadForDeployment(String deploymentId) async =>
      (await _bindings())[deploymentId] as String?;

  @override
  Future<void> saveForDeployment(String deploymentId, String passphrase) async {
    validateStudyExportPassphrase(passphrase);
    final bindings = await _bindings();
    if (bindings.entries.any(
      (entry) => entry.key != deploymentId && entry.value == passphrase,
    )) {
      throw const InvalidStudyExportPassphraseException();
    }
    await _keys.write(
      _deploymentKey,
      jsonEncode({...bindings, deploymentId: passphrase}),
    );
    // Keep the unbound legacy/pilot key intact for old archive recovery.
  }
}

final class MemoryExportPassphraseStore implements ExportPassphraseStore {
  String? _value;
  final Map<String, String> _bindings = {};

  @override
  Future<String?> loadForDeployment(String deploymentId) async =>
      _bindings[deploymentId];

  @override
  Future<void> saveForDeployment(String deploymentId, String passphrase) async {
    validateStudyExportPassphrase(passphrase);
    if (_bindings.entries.any(
      (entry) => entry.key != deploymentId && entry.value == passphrase,
    )) {
      throw const InvalidStudyExportPassphraseException();
    }
    _bindings[deploymentId] = passphrase;
  }

  @override
  Future<String?> load() async => _value;

  @override
  Future<void> save(String passphrase) async {
    validateStudyExportPassphrase(passphrase);
    _value = passphrase;
  }

  @override
  Future<void> clear() async {
    _value = null;
    _bindings.clear();
  }
}

void validateStudyExportPassphrase(String passphrase) {
  if (passphrase.length < 12) {
    throw const InvalidStudyExportPassphraseException();
  }
}

final class InvalidStudyExportPassphraseException implements Exception {
  const InvalidStudyExportPassphraseException();
  @override
  String toString() =>
      'Use a distinct passphrase of at least 12 characters for this participant.';
}
