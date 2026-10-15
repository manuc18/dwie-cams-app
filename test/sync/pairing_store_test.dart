import 'package:dwie_cams_app/storage/secure_key_store.dart';
import 'package:dwie_cams_app/sync/pairing_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'pairing persists across store recreation and clear preserves unrelated keys',
    () async {
      final keys = MemorySecureKeyStore();
      await keys.write('pin', 'unrelated');
      final store = PairingStore(keys);
      expect(await store.load(), isNull);
      await store.save(
        PairingState(
          endpoint: Uri.parse('https://synthetic.example'),
          deploymentId: 'existing-phone-id',
          token: 'opaque-upload-token',
        ),
      );
      final restored = await PairingStore(keys).load();
      expect(restored!.deploymentId, 'existing-phone-id');
      expect(restored.endpoint.toString(), 'https://synthetic.example');
      expect(restored.token, 'opaque-upload-token');
      expect(restored.toString(), isNot(contains('opaque-upload-token')));
      await PairingStore(keys).clear();
      expect(await store.load(), isNull);
      expect(await keys.read('pin'), 'unrelated');
    },
  );
}
