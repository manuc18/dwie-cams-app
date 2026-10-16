import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../study/study_models.dart';
import '../sync/status_outbox.dart';
import '../sync/status_v1.dart';
import 'study_repository.dart';

final class EncryptedSqliteRepository implements StudyRepository, StatusOutbox {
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
  Future<List<StudyEvent>> events({EventType? type}) async {
    final rows = await _db.query('events', orderBy: 'rowid ASC');
    final result = <StudyEvent>[];
    for (final row in rows) {
      final json = await _open(row);
      final event = StudyEvent.fromJson(json);
      if (type == null || event.type == type) {
        result.add(event);
      }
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
    // Reserve reset in the same transaction as the guard. A headless writer
    // already holding this database must not enqueue after this check.
    await _db.transaction((txn) async {
      await _checkPending(txn);
      await txn.insert('status_control', {
        'key': 'resetting',
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    });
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
  ) => _db.transaction((txn) async {
    if ((await txn.query('status_control')).isNotEmpty) {
      throw StateError('Deployment is being archived.');
    }
    final rows = await txn.query(
      'status_outbox',
      where: 'deployment_id = ?',
      whereArgs: [deploymentId],
    );
    final previous = rows.isEmpty ? null : await _open(rows.single);
    final revision = (previous?['revision'] as int? ?? 0) + 1;
    if (revision > 9007199254740991) {
      throw StateError('Status revision exhausted.');
    }
    final metadata = await txn.query('metadata');
    final values = <String, Map<String, Object?>>{};
    for (final row in metadata) {
      values[row['key']! as String] = await _open(row);
    }
    final enrollmentJson = values['enrollment'];
    final protocolJson = values['protocol'];
    final events = <StudyEvent>[];
    for (final row in await txn.query('events', orderBy: 'rowid ASC')) {
      events.add(StudyEvent.fromJson(await _open(row)));
    }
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
    await txn.insert('status_outbox', {
      'deployment_id': deploymentId,
      ...sealed,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  });

  @override
  Future<bool> acknowledgeStatus(
    String deploymentId,
    int revision,
    DateTime receivedAt,
  ) => _db.transaction((txn) async {
    final rows = await txn.query(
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
    await txn.update(
      'status_outbox',
      sealed,
      where: 'deployment_id = ?',
      whereArgs: [deploymentId],
    );
    return true;
  });

  Future<void> _checkPending(DatabaseExecutor database) async {
    for (final row in await database.query('status_outbox')) {
      if ((await _open(row))['pending'] == true) {
        throw const PendingStatusException();
      }
    }
  }

  @override
  Future<void> ensureNoPendingStatus() => _db.transaction(_checkPending);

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
