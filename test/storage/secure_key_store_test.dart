import 'dart:io';

import 'package:dwie_cams_app/storage/secure_key_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('dwie-key-test-');
  });

  tearDown(() async {
    await directory.delete(recursive: true);
  });

  test(
    'existing database without key is never assigned a replacement key',
    () async {
      final store = MemorySecureKeyStore.withoutDatabaseKey();
      final database = File('${directory.path}/dwie-study.db')
        ..writeAsBytesSync(<int>[1]);

      await expectLater(
        loadDatabaseKeyFor(database: database, store: store),
        throwsA(isA<DatabaseKeyUnavailableException>()),
      );
      expect(store.databaseKeyCreationCount, 0);
    },
  );

  test('first install creates one database key and then reuses it', () async {
    final store = MemorySecureKeyStore.withoutDatabaseKey();
    final database = File('${directory.path}/dwie-study.db');

    final first = await loadDatabaseKeyFor(database: database, store: store);
    final second = await loadDatabaseKeyFor(database: database, store: store);

    expect(await first.extractBytes(), await second.extractBytes());
    expect(store.databaseKeyCreationCount, 1);
  });
}
