import 'package:dwie_cams_app/storage/export_passphrase_store.dart';
import 'package:dwie_cams_app/storage/secure_key_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'study export passphrase is saved and replaced in secure storage',
    () async {
      final keys = MemorySecureKeyStore();
      final store = SecureExportPassphraseStore(keys);

      expect(await store.load(), isNull);
      await store.save('correct horse battery staple');
      expect(await store.load(), 'correct horse battery staple');
      await store.save('updated study passphrase');
      expect(await store.load(), 'updated study passphrase');
      expect(keys.debugValues.keys, contains('dwie_export_passphrase_v1'));
    },
  );

  test(
    'study export passphrase rejects fewer than twelve characters',
    () async {
      final store = MemoryExportPassphraseStore();

      await expectLater(
        store.save('too short'),
        throwsA(isA<InvalidStudyExportPassphraseException>()),
      );
      expect(await store.load(), isNull);
    },
  );
}
