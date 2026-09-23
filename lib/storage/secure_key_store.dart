import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class SecureKeyStore {
  Future<SecretKey?> readDatabaseKey();

  Future<SecretKey> createDatabaseKey();

  Future<String?> read(String key);

  Future<void> write(String key, String value);

  Future<void> delete(String key);
}

final class FlutterSecureKeyStore implements SecureKeyStore {
  FlutterSecureKeyStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String _databaseKeyName = 'dwie_database_key_v1';
  final FlutterSecureStorage _storage;

  @override
  Future<SecretKey?> readDatabaseKey() async {
    final existing = await _storage.read(key: _databaseKeyName);
    return existing == null ? null : SecretKey(base64Decode(existing));
  }

  @override
  Future<SecretKey> createDatabaseKey() async {
    final existing = await readDatabaseKey();
    if (existing != null) return existing;
    final key = await AesGcm.with256bits().newSecretKey();
    final bytes = await key.extractBytes();
    await _storage.write(key: _databaseKeyName, value: base64Encode(bytes));
    return SecretKey(bytes);
  }

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

final class MemorySecureKeyStore implements SecureKeyStore {
  MemorySecureKeyStore({List<int>? databaseKey})
    : _databaseKey = databaseKey ?? List<int>.filled(32, 9);

  MemorySecureKeyStore.withoutDatabaseKey() : _databaseKey = null;

  List<int>? _databaseKey;
  final Map<String, String> _values = <String, String>{};
  int databaseKeyCreationCount = 0;

  Map<String, String> get debugValues =>
      Map<String, String>.unmodifiable(_values);

  @override
  Future<SecretKey?> readDatabaseKey() async {
    final key = _databaseKey;
    return key == null ? null : SecretKey(key);
  }

  @override
  Future<SecretKey> createDatabaseKey() async {
    final existing = _databaseKey;
    if (existing != null) return SecretKey(existing);
    databaseKeyCreationCount += 1;
    final created = List<int>.filled(32, 9);
    _databaseKey = created;
    return SecretKey(created);
  }

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }
}

final class DatabaseKeyUnavailableException implements Exception {
  const DatabaseKeyUnavailableException();

  static const String code = 'database_key_unavailable';

  @override
  String toString() => code;
}

Future<SecretKey> loadDatabaseKeyFor({
  required File database,
  required SecureKeyStore store,
}) async {
  final existing = await store.readDatabaseKey();
  if (existing != null) return existing;
  if (await database.exists()) {
    throw const DatabaseKeyUnavailableException();
  }
  return store.createDatabaseKey();
}
