import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as path;

import '../storage/study_repository.dart';
import '../study/study_models.dart';

typedef ExportRandomBytes = List<int> Function(int count);

final class StudyExportService {
  StudyExportService({
    required Directory exportDirectory,
    ExportRandomBytes? randomBytes,
  }) : _exportDirectory = exportDirectory,
       _randomBytes = randomBytes ?? _secureRandomBytes;

  static const _magic = 'DWIE1';
  static const _iterations = 310000;
  static final _cipher = AesGcm.with256bits();
  static final _kdf = Pbkdf2.hmacSha256(iterations: _iterations, bits: 256);
  static final _sha256 = Sha256();

  final Directory _exportDirectory;
  final ExportRandomBytes _randomBytes;

  Future<String> createExport(
    RepositorySnapshot snapshot, {
    required String password,
  }) async {
    final enrollment = snapshot.enrollment;
    final protocol = snapshot.protocol;
    if (enrollment == null || protocol == null) {
      throw StateError('Cannot export an empty deployment.');
    }
    if (password.isEmpty) {
      throw const InvalidExportPasswordException();
    }
    await _exportDirectory.create(recursive: true);
    final files = await _payloadFiles(snapshot);
    final checksums = <String, String>{};
    for (final name in files.keys.toList()..sort()) {
      checksums[name] = base64Encode((await _sha256.hash(files[name]!)).bytes);
    }
    final manifest = <String, Object?>{
      'format_version': 1,
      'participant_id': enrollment.participantId,
      'deployment_id': enrollment.deploymentId,
      'protocol_version': enrollment.protocolVersion,
      'schema_version': protocol.schemaVersion,
      'record_count': snapshot.recordCount,
      'checksums_sha256': checksums,
    };
    files['manifest.json'] = utf8.encode(_canonicalJson(manifest));

    final archive = Archive();
    for (final name in files.keys.toList()..sort()) {
      final entry = ArchiveFile.bytes(name, files[name]!);
      entry.lastModTime = 0;
      entry.creationTime = 0;
      archive.add(entry);
    }
    final zipBytes = ZipEncoder().encodeBytes(archive);
    final salt = _randomBytes(16);
    final nonce = _randomBytes(12);
    final key = await _deriveKey(password, salt);
    final keyBytes = await key.extractBytes();
    final box = await _cipher.encrypt(zipBytes, secretKey: key, nonce: nonce);
    final keyCheck = await _sha256.hash(<int>[
      ...keyBytes,
      ...salt,
      ...utf8.encode(_magic),
    ]);
    final header = <String, Object?>{
      'version': 1,
      'kdf': 'PBKDF2-HMAC-SHA256',
      'iterations': _iterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(nonce),
      'mac': base64Encode(box.mac.bytes),
      'key_check': base64Encode(keyCheck.bytes),
    };
    final headerBytes = utf8.encode(_canonicalJson(header));
    final lengthBytes = ByteData(4)
      ..setUint32(0, headerBytes.length, Endian.big);
    final output = <int>[
      ...ascii.encode(_magic),
      ...lengthBytes.buffer.asUint8List(),
      ...headerBytes,
      ...box.cipherText,
    ];
    final safeDeployment = enrollment.deploymentId.replaceAll(
      RegExp('[^A-Za-z0-9_-]'),
      '_',
    );
    final exportPath = path.join(
      _exportDirectory.path,
      'DWIE_${enrollment.participantId}_$safeDeployment.dwie',
    );
    final tempPath = '$exportPath.partial';
    try {
      await File(tempPath).writeAsBytes(output, flush: true);
      if (await File(exportPath).exists()) {
        await File(exportPath).delete();
      }
      await File(tempPath).rename(exportPath);
      await verifyExport(exportPath, password: password);
      return exportPath;
    } on Object {
      final temporary = File(tempPath);
      if (await temporary.exists()) {
        await temporary.delete();
      }
      rethrow;
    }
  }

  Future<VerifiedStudyExport> verifyExport(
    String exportPath, {
    required String password,
  }) async {
    final bytes = await File(exportPath).readAsBytes();
    if (bytes.length < 10 ||
        ascii.decode(bytes.sublist(0, 5), allowInvalid: true) != _magic) {
      throw const CorruptExportException();
    }
    try {
      final headerLength = ByteData.sublistView(
        bytes,
        5,
        9,
      ).getUint32(0, Endian.big);
      final payloadOffset = 9 + headerLength;
      if (payloadOffset > bytes.length) {
        throw const CorruptExportException();
      }
      final header =
          (jsonDecode(utf8.decode(bytes.sublist(9, payloadOffset)))!
                  as Map<Object?, Object?>)
              .cast<String, Object?>();
      if (header['version'] != 1 || header['iterations'] != _iterations) {
        throw const CorruptExportException();
      }
      final salt = base64Decode(header['salt']! as String);
      final key = await _deriveKey(password, salt);
      final keyBytes = await key.extractBytes();
      final expectedCheck = (await _sha256.hash(<int>[
        ...keyBytes,
        ...salt,
        ...utf8.encode(_magic),
      ])).bytes;
      if (!_constantTimeEquals(
        expectedCheck,
        base64Decode(header['key_check']! as String),
      )) {
        throw const InvalidExportPasswordException();
      }
      late List<int> clearText;
      try {
        clearText = await _cipher.decrypt(
          SecretBox(
            bytes.sublist(payloadOffset),
            nonce: base64Decode(header['nonce']! as String),
            mac: Mac(base64Decode(header['mac']! as String)),
          ),
          secretKey: key,
        );
      } on SecretBoxAuthenticationError {
        throw const CorruptExportException();
      }
      final archive = ZipDecoder().decodeBytes(clearText, verify: true);
      final files = <String, List<int>>{
        for (final entry in archive.where((ArchiveFile entry) => entry.isFile))
          entry.name: entry.readBytes()!.toList(growable: false),
      };
      final manifestBytes = files['manifest.json'];
      if (manifestBytes == null) {
        throw const CorruptExportException();
      }
      final manifest =
          (jsonDecode(utf8.decode(manifestBytes))! as Map<Object?, Object?>)
              .cast<String, Object?>();
      final checksumMap =
          (manifest['checksums_sha256']! as Map<Object?, Object?>)
              .cast<String, Object?>();
      for (final entry in checksumMap.entries) {
        final content = files[entry.key];
        if (content == null ||
            base64Encode((await _sha256.hash(content)).bytes) != entry.value) {
          throw const CorruptExportException();
        }
      }
      return VerifiedStudyExport(
        header: Map<String, Object?>.unmodifiable(header),
        manifest: Map<String, Object?>.unmodifiable(manifest),
        files: Map<String, List<int>>.unmodifiable(files),
      );
    } on InvalidExportPasswordException {
      rethrow;
    } on CorruptExportException {
      rethrow;
    } on Object {
      throw const CorruptExportException();
    }
  }

  Future<Map<String, List<int>>> _payloadFiles(
    RepositorySnapshot snapshot,
  ) async {
    final grouped = <String, List<StudyEvent>>{
      'ema': <StudyEvent>[],
      'lab': <StudyEvent>[],
      'coverage': <StudyEvent>[],
      'sensing': <StudyEvent>[],
      'study': <StudyEvent>[],
    };
    for (final event in snapshot.events) {
      grouped[_domain(event.type)]!.add(event);
    }
    final files = <String, List<int>>{};
    for (final name in grouped.keys.toList()..sort()) {
      files['events/$name.ndjson'] = utf8.encode(
        grouped[name]!
            .map((StudyEvent event) => _canonicalJson(event.toJson()))
            .join('\n'),
      );
    }
    files['tables/ema.csv'] = utf8.encode(_emaCsv(snapshot.events));
    files['tables/lab_markers.csv'] = utf8.encode(
      _eventCsv(snapshot.events, <EventType>{
        EventType.labStarted,
        EventType.labEnded,
      }),
    );
    files['tables/coverage.csv'] = utf8.encode(
      _eventCsv(snapshot.events, <EventType>{
        EventType.emaMissed,
        EventType.collectionHealth,
      }),
    );
    files['tables/permissions.csv'] = utf8.encode(
      _eventCsv(snapshot.events, <EventType>{EventType.permissionChanged}),
    );
    return files;
  }

  static String _domain(EventType type) => switch (type) {
    EventType.emaSubmitted || EventType.emaMissed => 'ema',
    EventType.labStarted || EventType.labEnded => 'lab',
    EventType.permissionChanged || EventType.collectionHealth => 'coverage',
    EventType.screen ||
    EventType.appUsage ||
    EventType.steps ||
    EventType.battery ||
    EventType.connectivity => 'sensing',
    _ => 'study',
  };

  static String _emaCsv(List<StudyEvent> events) {
    final rows = <String>[
      'event_id,study_day,period,fatigue,stress,workload,sleep_quality,sleep_not_applicable,source_timestamp',
    ];
    for (final event in events.where(
      (StudyEvent event) => event.type == EventType.emaSubmitted,
    )) {
      rows.add(
        <Object?>[
          event.id,
          event.studyDay,
          event.payload['period'],
          event.payload['fatigue'],
          event.payload['stress'],
          event.payload['workload'],
          event.payload['sleep_quality'],
          event.payload['sleep_not_applicable'],
          event.sourceTime.sourceIso8601,
        ].map(_csv).join(','),
      );
    }
    return '${rows.join('\n')}\n';
  }

  static String _eventCsv(List<StudyEvent> events, Set<EventType> types) {
    final rows = <String>[
      'event_id,study_day,event_type,source_timestamp,payload_json',
    ];
    for (final event in events.where(
      (StudyEvent event) => types.contains(event.type),
    )) {
      rows.add(
        <Object?>[
          event.id,
          event.studyDay,
          event.type.name,
          event.sourceTime.sourceIso8601,
          _canonicalJson(event.payload),
        ].map(_csv).join(','),
      );
    }
    return '${rows.join('\n')}\n';
  }

  static String _csv(Object? value) {
    final text = value?.toString() ?? '';
    return '"${text.replaceAll('"', '""')}"';
  }

  static Future<SecretKey> _deriveKey(String password, List<int> salt) =>
      _kdf.deriveKeyFromPassword(password: password, nonce: salt);

  static String _canonicalJson(Object? value) => jsonEncode(_canonical(value));

  static Object? _canonical(Object? value) {
    if (value is Map<Object?, Object?>) {
      final keys = value.keys.cast<String>().toList()..sort();
      return <String, Object?>{
        for (final key in keys) key: _canonical(value[key]),
      };
    }
    if (value is List<Object?>) {
      return value.map<Object?>(_canonical).toList(growable: false);
    }
    return value;
  }

  static bool _constantTimeEquals(List<int> first, List<int> second) {
    if (first.length != second.length) return false;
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

final class VerifiedStudyExport {
  const VerifiedStudyExport({
    required this.header,
    required this.manifest,
    required this.files,
  });

  final Map<String, Object?> header;
  final Map<String, Object?> manifest;
  final Map<String, List<int>> files;
}

final class InvalidExportPasswordException implements Exception {
  const InvalidExportPasswordException();
}

final class CorruptExportException implements Exception {
  const CorruptExportException();
}
