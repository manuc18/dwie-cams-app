import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../study/study_models.dart';
import '../sync/status_outbox.dart';
import '../sync/status_v1.dart';
import '../sync/final_archive_outbox.dart';
import 'study_repository.dart';
import 'reset_file_lease.dart';

final class EncryptedSqliteRepository
    implements
        StudyRepository,
        StatusOutbox,
        SensingBatchRepository,
        StudyControlReader {
  EncryptedSqliteRepository({
    required DatabaseFactory databaseFactory,
    required this.databasePath,
    required SecretKey databaseKey,
    String Function()? timestampToken,
    this.singleInstance = true,
  }) : _databaseFactory = databaseFactory,
       _databaseKey = databaseKey,
       _timestampToken = timestampToken ?? _defaultTimestampToken;

  final DatabaseFactory _databaseFactory;
  final String databasePath;

  /// Headless runtimes must own a separate native connection so their close
  /// cannot invalidate a foreground repository using the same database path.
  final bool singleInstance;
  final SecretKey _databaseKey;
  final String Function() _timestampToken;
  final AesGcm _cipher = AesGcm.with256bits();
  Database? _database;

  Database get _db {
    final database = _database;
    if (database == null) {
      throw StateError('Repository is not initialized.');
    }
    return database;
  }

  @override
  Future<void> initialize() async {
    if (_database != null) {
      return;
    }
    await Directory(path.dirname(databasePath)).create(recursive: true);
    _database = await _databaseFactory.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(
        version: 2,
        singleInstance: singleInstance,
        onCreate: (Database database, int version) async {
          await database.execute('''
            CREATE TABLE metadata (
              key TEXT PRIMARY KEY,
              nonce BLOB NOT NULL,
              ciphertext BLOB NOT NULL,
              mac BLOB NOT NULL
            )
          ''');
          await database.execute('''
            CREATE TABLE events (
              event_id TEXT PRIMARY KEY,
              nonce BLOB NOT NULL,
              ciphertext BLOB NOT NULL,
              mac BLOB NOT NULL
            )
          ''');
          await _createOutbox(database);
        },
        onUpgrade: (database, oldVersion, newVersion) async {
          if (oldVersion < 2) await _createOutbox(database);
        },
      ),
    );
  }

  @override
  Future<void> saveEnrollment(
    Enrollment enrollment,
    StudyProtocolConfig protocol,
  ) async {
    await _writeMetadata('enrollment', enrollment.toJson());
    await _writeMetadata('protocol', protocol.toJson());
  }

  @override
  Future<Enrollment?> loadEnrollment() async {
    final json = await _readMetadata('enrollment');
    return json == null ? null : Enrollment.fromJson(json);
  }

  @override
  Future<StudyProtocolConfig?> loadProtocol() async {
    final json = await _readMetadata('protocol');
    return json == null ? null : StudyProtocolConfig.fromJson(json);
  }

  @override
  Future<void> append(StudyEvent event) async {
    final sealed = await _seal(event.toJson());
    try {
      await _db.insert('events', <String, Object?>{
        'event_id': event.id,
        ...sealed,
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw DuplicateEventException(event.id);
      }
      rethrow;
    }
  }

  @override
  Future<void> appendSensingBatch(List<StudyEvent> events) async {
    if (events.isEmpty) return;
    final ids = <String>{};
    final values = <String>[];
    String blob(List<int> bytes) =>
        "X'${bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join()}'";
    for (final event in events) {
      if (!ids.add(event.id)) throw DuplicateEventException(event.id);
    }
    final sealedEvents = await _sealEventsAwayFromUi(
      events,
      await _databaseKey.extractBytes(),
    );
    for (var index = 0; index < events.length; index++) {
      final event = events[index];
      final sealed = sealedEvents[index];
      values.add(
        '(CAST(${blob(utf8.encode(event.id))} AS TEXT),'
        '${blob(_bytes(sealed['nonce']))},'
        '${blob(_bytes(sealed['ciphertext']))},'
        '${blob(_bytes(sealed['mac']))})',
      );
    }
    // One autocommit statement keeps rollback atomic without a native lock
    // spanning Dart awaits on Android's shared SQL worker. Hex avoids bind limits.
    try {
      await _db.rawInsert(
        'INSERT INTO events (event_id, nonce, ciphertext, mac) VALUES '
        '${values.join(',')}',
      );
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        final existing = (await _db.query(
          'events',
          columns: ['event_id'],
        )).map((row) => row['event_id']).toSet();
        final duplicate = events.firstWhere(
          (event) => existing.contains(event.id),
          orElse: () => events.first,
        );
        throw DuplicateEventException(duplicate.id);
      }
      rethrow;
    }
  }

  @override
  Future<List<StudyEvent>> events({EventType? type}) => _readEvents(type: type);

  @override
  Future<List<StudyEvent>> studyEvents() => _readEvents(studyOnly: true);

  @override
  Future<int> eventCount() async =>
      (await _db.rawQuery(
            'SELECT COUNT(*) AS total FROM events',
          )).single['total']!
          as int;

  @override
  Future<Set<String>> eventIds() async => (await _db.query(
    'events',
    columns: ['event_id'],
  )).map((row) => row['event_id']! as String).toSet();

  Future<List<StudyEvent>> _readEvents({
    EventType? type,
    bool studyOnly = false,
  }) async {
    // Events are immutable. Fix the high-water mark, then page rather than send
    // the entire study through Android's cursor/platform codec in one response.
    final ceiling =
        (await _db.rawQuery(
              'SELECT MAX(rowid) AS last FROM events',
            )).single['last']
            as int? ??
        0;
    final key = await _databaseKey.extractBytes();
    final result = <StudyEvent>[];
    var after = 0;
    while (after < ceiling) {
      final rows = await _db.query(
        'events',
        columns: [
          'rowid AS position',
          'event_id',
          'nonce',
          'ciphertext',
          'mac',
        ],
        where:
            "rowid > ? AND rowid <= ?${studyOnly ? " AND event_id NOT LIKE 'native:%' AND event_id NOT LIKE 'usage:%'" : ''}",
        whereArgs: [after, ceiling],
        orderBy: 'rowid ASC',
        limit: 128,
      );
      if (rows.isEmpty) break;
      after = rows.last['position']! as int;
      final decoded = await _decodeEventsAwayFromUi(rows, key);
      result.addAll(
        decoded.where(
          (event) =>
              (type == null || event.type == type) &&
              (!studyOnly || !_passiveTypes.contains(event.type)),
        ),
      );
    }
    return List<StudyEvent>.unmodifiable(result);
  }

  @override
  Future<RepositorySnapshot> snapshot() async => RepositorySnapshot(
    enrollment: await loadEnrollment(),
    protocol: await loadProtocol(),
    events: await events(),
  );

  @override
  Future<String> archiveAndReset() async {
    final lease = ResetFileLease.acquire('$databasePath.reset.lock');
    try {
      // A different repository may have completed a reset since this handle
      // opened. Under exclusive ownership, reopen the current active path.
      await close();
      await initialize();
      return await _archiveWhileOwned();
    } finally {
      lease.close();
    }
  }

  Future<String> _archiveWhileOwned() async {
    await FinalArchiveOutbox.forDatabase(databasePath).ensureNoPending();
    // Renaming only the main file is safe for our default DELETE journal mode,
    // not WAL (which can keep committed records in a separate -wal file).
    final journal = (await _db.rawQuery(
      'PRAGMA journal_mode',
    )).single.values.single;
    if (journal != 'delete') {
      throw StateError('Archive requires SQLite DELETE journal mode.');
    }
    await ensureNoPendingStatus();
    final enrollment = await loadEnrollment();
    final deploymentId = enrollment?.deploymentId ?? 'empty';
    final extension = path.extension(databasePath);
    final base = path.basenameWithoutExtension(databasePath);
    final safeDeployment = deploymentId.replaceAll(
      RegExp('[^A-Za-z0-9_-]'),
      '_',
    );
    final archivePath = path.join(
      path.dirname(databasePath),
      '$base.$safeDeployment.${_timestampToken()}.archive$extension',
    );
    if (await File(archivePath).exists()) {
      throw StateError('Deployment archive already exists: $archivePath');
    }
    await _reserveReset();
    await close();
    try {
      if (await File(databasePath).exists()) {
        await File(databasePath).rename(archivePath);
      }
    } on Object {
      await initialize();
      await _db.delete('status_control');
      rethrow;
    }
    await initialize();
    return archivePath;
  }

  static Future<void> _createOutbox(Database database) async {
    await database.execute('''CREATE TABLE status_outbox (
      deployment_id TEXT PRIMARY KEY,
      nonce BLOB NOT NULL, ciphertext BLOB NOT NULL, mac BLOB NOT NULL
    )''');
    await database.execute(
      'CREATE TABLE status_control (key TEXT PRIMARY KEY)',
    );
  }

  @override
  Future<PendingStatus?> latestStatus(String deploymentId) async {
    final rows = await _db.query(
      'status_outbox',
      where: 'deployment_id = ?',
      whereArgs: [deploymentId],
    );
    if (rows.isEmpty) return null;
    final value = await _open(rows.single);
    return PendingStatus(
      deploymentId: deploymentId,
      revision: value['revision']! as int,
      payload: value['payload']! as String,
      pending: value['pending']! as bool,
      receivedAt: value['received_at'] == null
          ? null
          : DateTime.parse(value['received_at']! as String),
    );
  }

  @override
  Future<void> queueStatus(
    String deploymentId,
    StatusV1 Function(int, RepositorySnapshot) project,
  ) async {
    // Each SQL call is autocommit. Never hold a native write lock while Dart
    // decrypts/projects/encrypts: Android sqflite shares one SQL worker across
    // independent connections, so a blocked second writer can prevent COMMIT.
    for (var attempt = 0; attempt < 16; attempt++) {
      // A single SELECT gives a coherent snapshot without a Dart transaction.
      final rows = await _db.rawQuery(
        '''
        SELECT 'metadata' AS section, key, nonce, ciphertext, mac, 0 AS position
          FROM metadata
        UNION ALL
        SELECT 'event', event_id, nonce, ciphertext, mac, rowid FROM events
          WHERE event_id NOT LIKE 'native:%' AND event_id NOT LIKE 'usage:%'
        UNION ALL
        SELECT 'status', deployment_id, nonce, ciphertext, mac, 0
          FROM status_outbox WHERE deployment_id = ?
        UNION ALL
        SELECT 'control', key, NULL, NULL, NULL, 0 FROM status_control
        ORDER BY section, position
      ''',
        [deploymentId],
      );
      if (rows.any((row) => row['section'] == 'control')) {
        throw StateError('Deployment is being archived.');
      }
      final statusRows = rows.where((row) => row['section'] == 'status');
      final previousRow = statusRows.isEmpty ? null : statusRows.single;
      final previous = previousRow == null ? null : await _open(previousRow);
      final revision = (previous?['revision'] as int? ?? 0) + 1;
      if (revision > 9007199254740991) {
        throw StateError('Status revision exhausted.');
      }
      final metadata = rows
          .where((row) => row['section'] == 'metadata')
          .toList();
      final values = <String, Map<String, Object?>>{};
      for (final row in metadata) {
        values[row['key']! as String] = await _open(row);
      }
      final enrollmentJson = values['enrollment'];
      final protocolJson = values['protocol'];
      // Status uses task/control records, never passive sensor payloads.
      final events = (await _decodeEventsAwayFromUi(
        rows.where((row) => row['section'] == 'event').toList(),
        await _databaseKey.extractBytes(),
      )).where((event) => !_passiveTypes.contains(event.type)).toList();
      final snapshot = RepositorySnapshot(
        enrollment: enrollmentJson == null
            ? null
            : Enrollment.fromJson(enrollmentJson),
        protocol: protocolJson == null
            ? null
            : StudyProtocolConfig.fromJson(protocolJson),
        events: events,
      );
      if (snapshot.enrollment?.deploymentId != deploymentId) {
        throw StateError('Outbox enrollment changed.');
      }
      final status = project(revision, snapshot);
      if (status.deploymentId != deploymentId || status.revision != revision) {
        throw StateError('Status does not match outbox identity.');
      }
      final sealed = await _seal({
        'revision': revision,
        'payload': _canonicalJson(status.toJson()),
        'pending': true,
        'received_at': previous?['received_at'],
      });
      final args = <Object?>[
        deploymentId,
        sealed['nonce'],
        sealed['ciphertext'],
        sealed['mac'],
      ];
      final sameStatus = _sameRow(
        'status_outbox',
        'deployment_id',
        deploymentId,
        previousRow,
        args,
      );
      final sameMetadata = _sameRows('metadata', 'key', metadata, args);
      final inserted = await _db.rawInsert('''
        INSERT OR REPLACE INTO status_outbox
          (deployment_id, nonce, ciphertext, mac)
        SELECT ?, ?, ?, ? WHERE NOT EXISTS (SELECT 1 FROM status_control)
          AND $sameStatus AND $sameMetadata
      ''', args);
      if (inserted > 0) return;
      // Only a changed snapshot retries; no busy-lock or event-write retries.
    }
    throw StateError('Status changed repeatedly while queueing; retry later.');
  }

  @override
  Future<bool> acknowledgeStatus(
    String deploymentId,
    int revision,
    DateTime receivedAt,
  ) async {
    final rows = await _db.query(
      'status_outbox',
      where: 'deployment_id = ?',
      whereArgs: [deploymentId],
    );
    if (rows.isEmpty) return false;
    final value = await _open(rows.single);
    if (value['revision'] != revision) return false;
    final sealed = await _seal({
      ...value,
      'pending': false,
      'received_at': receivedAt.toUtc().toIso8601String(),
    });
    final row = rows.single;
    final updated = await _db.update(
      'status_outbox',
      sealed,
      where:
          'deployment_id = ? AND nonce = ? AND ciphertext = ? AND mac = ? '
          'AND NOT EXISTS (SELECT 1 FROM status_control)',
      whereArgs: [deploymentId, row['nonce'], row['ciphertext'], row['mac']],
    );
    return updated == 1;
  }

  Future<void> _checkPending(List<Map<String, Object?>> rows) async {
    for (final row in rows) {
      if ((await _open(row))['pending'] == true) {
        throw const PendingStatusException();
      }
    }
  }

  @override
  Future<void> ensureNoPendingStatus() async =>
      _checkPending(await _db.query('status_outbox'));

  Future<void> _reserveReset() async {
    for (var attempt = 0; attempt < 16; attempt++) {
      final rows = await _db.query('status_outbox');
      await _checkPending(rows);
      final control = await _db.query('status_control');
      if (control.isNotEmpty) {
        if (control.length == 1 && control.single['key'] == 'resetting') {
          // The file lease excludes a live reset. This durable reservation is
          // from an interrupted owner; queue and ack cannot mutate it.
          return;
        }
        throw StateError('Unrecognized archive control state.');
      }
      final args = <Object?>[];
      final unchanged = _sameRows('status_outbox', 'deployment_id', rows, args);
      final inserted = await _db.rawInsert('''
        INSERT OR IGNORE INTO status_control (key)
        SELECT 'resetting' WHERE $unchanged
          AND NOT EXISTS (SELECT 1 FROM status_control)
      ''', args);
      if (inserted > 0) return;
    }
    throw StateError('Status changed repeatedly while reserving reset.');
  }

  // Compare encrypted bytes, not plaintext fields. The SQL statement checks
  // identity and writes atomically; async crypto never owns a SQLite lock.
  static String _sameRow(
    String table,
    String keyColumn,
    Object? key,
    Map<String, Object?>? row,
    List<Object?> args,
  ) {
    args.add(key);
    if (row == null) {
      return 'NOT EXISTS (SELECT 1 FROM $table WHERE $keyColumn = ?)';
    }
    args.addAll([row['nonce'], row['ciphertext'], row['mac']]);
    return 'EXISTS (SELECT 1 FROM $table WHERE $keyColumn = ? '
        'AND nonce = ? AND ciphertext = ? AND mac = ?)';
  }

  static String _sameRows(
    String table,
    String keyColumn,
    List<Map<String, Object?>> rows,
    List<Object?> args,
  ) {
    args.add(rows.length);
    final conditions = <String>['(SELECT count(*) FROM $table) = ?'];
    for (final row in rows) {
      conditions.add(_sameRow(table, keyColumn, row[keyColumn], row, args));
    }
    return '(${conditions.join(' AND ')})';
  }

  @override
  Future<void> close() async {
    final database = _database;
    _database = null;
    await database?.close();
  }

  Future<void> _writeMetadata(String key, Map<String, Object?> value) async {
    final sealed = await _seal(value);
    await _db.insert('metadata', <String, Object?>{
      'key': key,
      ...sealed,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<Map<String, Object?>?> _readMetadata(String key) async {
    final rows = await _db.query(
      'metadata',
      where: 'key = ?',
      whereArgs: <Object?>[key],
      limit: 1,
    );
    return rows.isEmpty ? null : _open(rows.single);
  }

  Future<Map<String, Object?>> _seal(Map<String, Object?> value) async {
    final clearText = utf8.encode(_canonicalJson(value));
    final nonce = _cipher.newNonce();
    final box = await _cipher.encrypt(
      clearText,
      secretKey: _databaseKey,
      nonce: nonce,
    );
    return <String, Object?>{
      'nonce': box.nonce,
      'ciphertext': box.cipherText,
      'mac': box.mac.bytes,
    };
  }

  Future<Map<String, Object?>> _open(Map<String, Object?> row) async {
    final clearText = await _cipher.decrypt(
      SecretBox(
        _bytes(row['ciphertext']),
        nonce: _bytes(row['nonce']),
        mac: Mac(_bytes(row['mac'])),
      ),
      secretKey: _databaseKey,
    );
    final decoded =
        jsonDecode(utf8.decode(clearText))! as Map<Object?, Object?>;
    return decoded.cast<String, Object?>();
  }

  static List<int> _bytes(Object? value) => (value! as List<int>).cast<int>();

  static String _canonicalJson(Object? value) => jsonEncode(_canonical(value));

  static Object? _canonical(Object? value) {
    if (value is Map<Object?, Object?>) {
      final keys = value.keys.map((Object? key) => key! as String).toList()
        ..sort();
      return <String, Object?>{
        for (final key in keys) key: _canonical(value[key]),
      };
    }
    if (value is List<Object?>) {
      return value.map<Object?>(_canonical).toList(growable: false);
    }
    return value;
  }

  static String _defaultTimestampToken() =>
      DateTime.now().toUtc().toIso8601String().replaceAll(RegExp('[-:.]'), '');
}

const _passiveTypes = {
  EventType.screen,
  EventType.steps,
  EventType.appUsage,
  EventType.battery,
  EventType.connectivity,
};

// Top-level closures capture only transferable values, never the SQL connection.
Future<List<StudyEvent>> _decodeEventsAwayFromUi(
  List<Map<String, Object?>> rows,
  List<int> keyBytes,
) => Isolate.run(() async {
  final cipher = AesGcm.with256bits();
  final key = SecretKey(keyBytes);
  final events = <StudyEvent>[];
  for (final row in rows) {
    final clear = await cipher.decrypt(
      SecretBox(
        (row['ciphertext']! as List<int>),
        nonce: row['nonce']! as List<int>,
        mac: Mac(row['mac']! as List<int>),
      ),
      secretKey: key,
    );
    events.add(
      StudyEvent.fromJson(
        (jsonDecode(utf8.decode(clear)) as Map).cast<String, Object?>(),
      ),
    );
  }
  return events;
});

Future<List<Map<String, Object?>>> _sealEventsAwayFromUi(
  List<StudyEvent> events,
  List<int> keyBytes,
) => Isolate.run(() async {
  final cipher = AesGcm.with256bits();
  final key = SecretKey(keyBytes);
  final sealed = <Map<String, Object?>>[];
  for (final event in events) {
    final nonce = cipher.newNonce();
    final box = await cipher.encrypt(
      utf8.encode(EncryptedSqliteRepository._canonicalJson(event.toJson())),
      secretKey: key,
      nonce: nonce,
    );
    sealed.add({
      'nonce': box.nonce,
      'ciphertext': box.cipherText,
      'mac': box.mac.bytes,
    });
  }
  return sealed;
});
