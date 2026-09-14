import 'secure_key_store.dart';

abstract interface class ExportPassphraseStore {
  Future<String?> load();

  Future<void> save(String passphrase);

  Future<void> clear();
}

final class SecureExportPassphraseStore implements ExportPassphraseStore {
  SecureExportPassphraseStore(this._keys);

  static const _storageKey = 'dwie_export_passphrase_v1';
  final SecureKeyStore _keys;

  @override
  Future<String?> load() => _keys.read(_storageKey);

  @override
  Future<void> save(String passphrase) async {
    validateStudyExportPassphrase(passphrase);
    await _keys.write(_storageKey, passphrase);
  }

  @override
  Future<void> clear() => _keys.delete(_storageKey);
}

final class MemoryExportPassphraseStore implements ExportPassphraseStore {
  String? _value;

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
  }
}

void validateStudyExportPassphrase(String passphrase) {
  if (passphrase.length < 12) {
    throw const InvalidStudyExportPassphraseException();
  }
}

final class InvalidStudyExportPassphraseException implements Exception {
  const InvalidStudyExportPassphraseException();
}
