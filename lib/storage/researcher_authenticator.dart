import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'secure_key_store.dart';

typedef AuthClock = DateTime Function();
typedef SecureRandomBytes = List<int> Function(int count);

abstract interface class ResearcherAuthentication {
  Future<bool> hasPin();
  Future<bool> authenticate(String pin);
}

final class ResearcherAuthenticator implements ResearcherAuthentication {
  ResearcherAuthenticator({
    required SecureKeyStore store,
    AuthClock? now,
    SecureRandomBytes? randomBytes,
  }) : _store = store,
       _now = now ?? DateTime.now,
       _randomBytes = randomBytes ?? _secureRandomBytes;

  static const _saltKey = 'dwie_researcher_pin_salt_v1';
  static const _hashKey = 'dwie_researcher_pin_hash_v1';
  static const _failuresKey = 'dwie_researcher_pin_failures_v1';
  static const _lockoutKey = 'dwie_researcher_pin_lockout_v1';
  static final RegExp _pinPattern = RegExp(r'^\d{6}$');
  static final Pbkdf2 _kdf = Pbkdf2.hmacSha256(iterations: 310000, bits: 256);

  final SecureKeyStore _store;
  final AuthClock _now;
  final SecureRandomBytes _randomBytes;

  @override
  Future<bool> hasPin() async => await _store.read(_hashKey) != null;

  Future<void> setPin(String pin, String confirmation) async {
    if (!_pinPattern.hasMatch(pin)) {
      throw const InvalidPinFormatException();
    }
    if (pin != confirmation) {
      throw const PinConfirmationException();
    }
    final salt = _randomBytes(16);
    final hash = await _derive(pin, salt);
    await _store.write(_saltKey, base64Encode(salt));
    await _store.write(_hashKey, base64Encode(hash));
    await _clearFailures();
  }

  @override
  Future<bool> authenticate(String pin) async {
    final lockout = DateTime.tryParse(await _store.read(_lockoutKey) ?? '');
    if (lockout != null && _now().isBefore(lockout)) {
      throw ResearcherLockedException(lockout);
    }
    final saltValue = await _store.read(_saltKey);
    final expectedValue = await _store.read(_hashKey);
    if (saltValue == null || expectedValue == null) {
      return false;
    }
    final actual = await _derive(pin, base64Decode(saltValue));
    final matches = _constantTimeEquals(actual, base64Decode(expectedValue));
    if (matches) {
      await _clearFailures();
      return true;
    }
    final failures =
        (int.tryParse(await _store.read(_failuresKey) ?? '') ?? 0) + 1;
    if (failures >= 5) {
      final until = _now().add(const Duration(minutes: 5));
      await _store.write(_failuresKey, '0');
      await _store.write(_lockoutKey, until.toUtc().toIso8601String());
      throw ResearcherLockedException(until);
    }
    await _store.write(_failuresKey, '$failures');
    return false;
  }

  Future<List<int>> _derive(String pin, List<int> salt) async =>
      (await _kdf.deriveKeyFromPassword(
        password: pin,
        nonce: salt,
      )).extractBytes();

  Future<void> _clearFailures() async {
    await _store.write(_failuresKey, '0');
    await _store.delete(_lockoutKey);
  }

  static bool _constantTimeEquals(List<int> first, List<int> second) {
    if (first.length != second.length) {
      return false;
    }
    var difference = 0;
    for (var i = 0; i < first.length; i++) {
      difference |= first[i] ^ second[i];
    }
    return difference == 0;
  }

  static List<int> _secureRandomBytes(int count) {
    final random = Random.secure();
    return List<int>.generate(count, (_) => random.nextInt(256));
  }
}

final class InvalidPinFormatException implements Exception {
  const InvalidPinFormatException();
}

final class PinConfirmationException implements Exception {
  const PinConfirmationException();
}

final class ResearcherLockedException implements Exception {
  const ResearcherLockedException(this.until);

  final DateTime until;
}
