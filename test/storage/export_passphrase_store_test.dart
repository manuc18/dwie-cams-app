import 'package:dwie_cams_app/storage/export_passphrase_store.dart';
import 'package:dwie_cams_app/storage/secure_key_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'deployment bindings prevent reuse and preserve prior recovery keys',
    () async {
      final keys = MemorySecureKeyStore();
      final store = SecureExportPassphraseStore(keys);
      await store.save('legacy pilot recovery passphrase');
      await store.saveForDeployment(
        'deployment-one',
        'participant one unique secret',
      );
      expect(await store.loadForDeployment('deployment-two'), isNull);
      await expectLater(
        store.saveForDeployment(
          'deployment-two',
          'participant one unique secret',
        ),
        throwsA(isA<InvalidStudyExportPassphraseException>()),
      );
      await store.saveForDeployment(
        'deployment-two',
        'participant two unique secret',
      );
      final reopened = SecureExportPassphraseStore(keys);
      expect(
        await reopened.loadForDeployment('deployment-one'),
        'participant one unique secret',
      );
      expect(
        await reopened.loadForDeployment('deployment-two'),
        'participant two unique secret',
      );
      expect(await reopened.load(), 'legacy pilot recovery passphrase');
      await reopened.clear();
      expect(await reopened.loadForDeployment('deployment-one'), isNull);
      expect(await reopened.loadForDeployment('deployment-two'), isNull);
    },
  );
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
