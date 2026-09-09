import 'package:dwie_cams_app/storage/researcher_authenticator.dart';
import 'package:dwie_cams_app/storage/secure_key_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late MemorySecureKeyStore store;
  late DateTime now;
  late ResearcherAuthenticator authenticator;

  setUp(() {
    store = MemorySecureKeyStore();
    now = DateTime.utc(2026, 12, 1, 8);
    authenticator = ResearcherAuthenticator(
      store: store,
      now: () => now,
      randomBytes: (int count) => List<int>.filled(count, 7),
    );
  });

  test('sets a confirmed six-digit PIN and stores no plaintext', () async {
    await expectLater(
      authenticator.setPin('12345', '12345'),
      throwsA(isA<InvalidPinFormatException>()),
    );
    await expectLater(
      authenticator.setPin('123456', '654321'),
      throwsA(isA<PinConfirmationException>()),
    );

    await authenticator.setPin('123456', '123456');

    expect(await authenticator.hasPin(), isTrue);
    expect(store.debugValues.values.join(), isNot(contains('123456')));
    expect(await authenticator.authenticate('123456'), isTrue);
  });

  test('locks for five minutes after five failed attempts', () async {
    await authenticator.setPin('123456', '123456');
    for (var attempt = 0; attempt < 4; attempt++) {
      expect(await authenticator.authenticate('000000'), isFalse);
    }
    await expectLater(
      authenticator.authenticate('000000'),
      throwsA(isA<ResearcherLockedException>()),
    );
    await expectLater(
      authenticator.authenticate('123456'),
      throwsA(isA<ResearcherLockedException>()),
    );

    now = now.add(const Duration(minutes: 5, seconds: 1));
    expect(await authenticator.authenticate('123456'), isTrue);
  });
}
