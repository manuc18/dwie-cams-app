import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as path;

import '../sensing/sensing_feature_deriver.dart';
import '../storage/study_repository.dart';
import '../study/ema_instrument.dart';
import '../study/ema_window_identity.dart';
import '../study/pss10_instrument.dart';
import '../study/post_task_rating_instrument.dart';
import '../study/study_models.dart';
import '../study/vas_f_instrument.dart';

typedef ExportRandomBytes = List<int> Function(int count);

abstract interface class StudyExporter {
  Future<String> createExport(
    RepositorySnapshot snapshot, {
    required String password,
  });
}

final class StudyExportService implements StudyExporter {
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

  @override
  Future<String> createExport(
    RepositorySnapshot snapshot, {
    required String password,
  }) => _exportAwayFromUi(
    snapshot,
    password,
    _exportDirectory.path,
    _randomBytes(16),
    _randomBytes(12),
  );

  Future<String> _createExport(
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
      'export_pipeline': 'responsive-export-v1',
      'participant_id': enrollment.participantId,
      'deployment_id': enrollment.deploymentId,
      'protocol_version': enrollment.protocolVersion,
      'effective_protocol_version':
          snapshot.events.any(
            (event) => event.type == EventType.labProtocolUpgraded,
          )
          ? StudySchema.protocolVersion
          : enrollment.protocolVersion,
      'schema_version': StudySchema.currentVersion,
      'schema_versions':
          (snapshot.events
              .map((StudyEvent event) => event.schemaVersion)
              .toSet()
              .toList()
            ..sort()),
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
    final shortDeployment = safeDeployment.length <= 12
        ? safeDeployment
        : safeDeployment.substring(0, 12);
    final participantToken = enrollment.participantId
        .replaceFirst(RegExp('^DWIE-'), '')
        .replaceAll(RegExp('[^A-Za-z0-9_-]'), '_');
    final exportPath = path.join(
      _exportDirectory.path,
      'DWIE_${participantToken}_$shortDeployment.dwie',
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

  Future<Directory> extractVerifiedExport({
    required String inputPath,
    required Directory outputDirectory,
    required String password,
  }) async {
    final verified = await verifyExport(inputPath, password: password);
    if (await outputDirectory.exists()) {
      throw const ExportDestinationException();
    }
    final temporary = Directory('${outputDirectory.path}.partial');
    if (await temporary.exists()) {
      await temporary.delete(recursive: true);
    }
    try {
      await temporary.create(recursive: true);
      for (final entry in verified.files.entries) {
        _validateArchivePath(entry.key);
        final destination = File(
          path.joinAll(<String>[
            temporary.path,
            ...path.posix.split(entry.key),
          ]),
        );
        await destination.parent.create(recursive: true);
        await destination.writeAsBytes(entry.value, flush: true);
      }
      return await temporary.rename(outputDirectory.path);
    } on Object {
      if (await temporary.exists()) {
        await temporary.delete(recursive: true);
      }
      rethrow;
    }
  }

  static void _validateArchivePath(String name) {
    final normalized = path.posix.normalize(name);
    if (path.posix.isAbsolute(name) ||
        normalized != name ||
        path.posix.split(name).contains('..')) {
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
      'tasks': <StudyEvent>[],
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
    files['tables/ema_windows.csv'] = utf8.encode(_emaWindowsCsv(snapshot));
    files['tables/lab_markers.csv'] = utf8.encode(
      _eventCsv(snapshot.events, <EventType>{
        EventType.labStarted,
        EventType.labEnded,
      }),
    );
    files['tables/lab_timeline.csv'] = utf8.encode(
      _labTimelineCsv(snapshot.events),
    );
    files['tables/pss10_responses.csv'] = utf8.encode(
      _pss10ResponsesCsv(snapshot.events),
    );
    files['tables/pss10_scores.csv'] = utf8.encode(
      _pss10ScoresCsv(snapshot.events),
    );
    files['tables/post_task_ratings.csv'] = utf8.encode(
      _postTaskRatingsCsv(snapshot.events),
    );
    files['tables/vas_f_responses.csv'] = utf8.encode(
      _vasFResponsesCsv(snapshot.events),
    );
    files['tables/vas_f_scores.csv'] = utf8.encode(
      _vasFScoresCsv(snapshot.events),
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
    files['tables/sensing.csv'] = utf8.encode(_sensingCsv(snapshot.events));
    final sensingFeatures = SensingFeatureDeriver.derive(snapshot.events);
    files['tables/sensing_daily.csv'] = utf8.encode(
      _featureCsv(sensingFeatures.daily),
    );
    files['tables/sensing_hourly.csv'] = utf8.encode(
      _featureCsv(sensingFeatures.hourly),
    );
    files['tables/sensing_coverage.csv'] = utf8.encode(
      _featureCsv(sensingFeatures.coverage),
    );
    files['tables/pvt_sessions.csv'] = utf8.encode(
      _pvtSessionsCsv(snapshot.events),
    );
    files['tables/pvt_trials.csv'] = utf8.encode(
      _trialCsv(snapshot.events, EventType.pvtCompleted),
    );
    files['tables/flanker_sessions.csv'] = utf8.encode(
      _flankerSessionsCsv(snapshot.events),
    );
    files['tables/flanker_trials.csv'] = utf8.encode(
      _trialCsv(snapshot.events, EventType.flankerCompleted),
    );
    files['tables/cbi_s_responses.csv'] = utf8.encode(
      _cbiResponsesCsv(snapshot.events),
    );
    files['tables/cbi_s_scores.csv'] = utf8.encode(
      _cbiScoresCsv(snapshot.events),
    );
    files['tables/task_attempts.csv'] = utf8.encode(
      _taskAttemptsCsv(snapshot.events),
    );
    files['data_dictionary.csv'] = utf8.encode(_dataDictionaryCsv());
    return files;
  }

  static String _domain(EventType type) => switch (type) {
    EventType.emaSubmitted || EventType.emaMissed => 'ema',
    EventType.taskStarted ||
    EventType.taskAborted ||
    EventType.questionnaireDraftSaved ||
    EventType.pvtCompleted ||
    EventType.flankerCompleted ||
    EventType.cbiSSubmitted => 'tasks',
    EventType.labStarted ||
    EventType.labProtocolUpgraded ||
    EventType.labQuestionnaireDraftSaved ||
    EventType.pss10Submitted ||
    EventType.labFirstExperimentEnded ||
    EventType.postTaskRatingSubmitted ||
    EventType.vasFSubmitted ||
    EventType.labExperimentStarted ||
    EventType.labExperimentEnded ||
    EventType.labEnded => 'lab',
    EventType.permissionChanged || EventType.collectionHealth => 'coverage',
    EventType.screen ||
    EventType.appUsage ||
    EventType.steps ||
    EventType.battery ||
    EventType.connectivity => 'sensing',
    _ => 'study',
  };

  static String _emaWindowsCsv(RepositorySnapshot snapshot) {
    final lab = snapshot.enrollment!.labDate;
    final groups = <String, List<StudyEvent>>{};
    for (final event in snapshot.events) {
      final window = EmaWindowIdentity.fromEvent(event, lab);
      if (window == null) continue;
      final key = jsonEncode([
        event.participantId,
        event.deploymentId,
        window.date,
        window.period,
      ]);
      (groups[key] ??= []).add(event);
    }
    final rows = <List<Object?>>[
      [
        'participant_id',
        'deployment_id',
        'window_date',
        'relative_day',
        'ordinal_day',
        'period',
        'status',
        'missed_window',
        'raw_submitted_record_count',
        'raw_missed_record_count',
        'duplicate_missed_record_count',
        'first_logged_timestamp',
        'last_logged_timestamp',
        'source_event_ids_json',
      ],
    ];
    for (final key in groups.keys.toList()..sort()) {
      final events = groups[key]!
        ..sort((a, b) {
          final time = a.sourceTime.utcTimestamp.compareTo(
            b.sourceTime.utcTimestamp,
          );
          return time == 0 ? a.id.compareTo(b.id) : time;
        });
      final first = events.first, last = events.last;
      final window = EmaWindowIdentity.fromEvent(first, lab)!;
      final submitted = events
          .where((e) => e.type == EventType.emaSubmitted)
          .length;
      final missed = events.where((e) => e.type == EventType.emaMissed).length;
      rows.add([
        first.participantId,
        first.deploymentId,
        window.date,
        window.relativeDay,
        window.relativeDay +
            (snapshot.protocol ?? const StudyProtocolConfig.phase1())
                .baselineDays +
            1,
        window.period,
        submitted > 0 ? 'submitted' : 'missed',
        submitted > 0 ? 0 : 1,
        submitted,
        missed,
        max(0, missed - 1),
        first.sourceTime.sourceIso8601,
        last.sourceTime.sourceIso8601,
        jsonEncode(events.map((e) => e.id).toList()),
      ]);
    }
    return '${rows.map((row) => row.map(_csv).join(',')).join('\n')}\n';
  }

  static String _emaCsv(List<StudyEvent> events) {
    final rows = <String>[
      <String>[
        ..._assessmentHeader,
        'question_id',
        'question_text',
        'score',
        'response_anchor',
        'scale_min',
        'scale_max',
      ].map(_csv).join(','),
    ];
    for (final event in events.where(
      (StudyEvent event) => event.type == EventType.emaSubmitted,
    )) {
      final answers = _emaAnswers(event);
      for (final answer in answers) {
        rows.add(
          <Object?>[
            ..._assessmentBase(event),
            answer.id,
            answer.question,
            answer.score,
            answer.anchor,
            event.schemaVersion >= 3 ? 1 : 0,
            event.schemaVersion >= 3 ? 7 : 10,
          ].map(_csv).join(','),
        );
      }
    }
    return '${rows.join('\n')}\n';
  }

  static List<_EmaAnswer> _emaAnswers(StudyEvent event) {
    if (event.schemaVersion >= 2) {
      final periodName = event.payload['period'];
      final responses = event.payload['responses'];
      if (periodName is! String || responses is! Map<Object?, Object?>) {
        return const <_EmaAnswer>[];
      }
      final period = EmaPeriod.values.cast<EmaPeriod?>().firstWhere(
        (EmaPeriod? value) => value?.name == periodName,
        orElse: () => null,
      );
      if (period == null) return const <_EmaAnswer>[];
      final scores = responses.cast<String, Object?>();
      return EmaInstrument.forPeriod(period).questions
          .where((EmaQuestion question) => scores[question.id] is num)
          .map(
            (EmaQuestion question) => _EmaAnswer(
              question.id,
              question.prompt,
              (scores[question.id]! as num).toInt(),
              event.schemaVersion >= 3
                  ? question.scale.labelFor(
                      (scores[question.id]! as num).toInt(),
                    )
                  : '',
            ),
          )
          .toList(growable: false);
    }
    const legacyQuestions = <String, String>{
      'fatigue': 'How fatigued do you feel?',
      'stress': 'How stressed do you feel?',
      'workload': 'How high is your workload?',
      'sleep_quality': 'How was your sleep quality?',
    };
    return legacyQuestions.entries
        .where((entry) => event.payload[entry.key] is num)
        .map(
          (entry) => _EmaAnswer(
            entry.key,
            entry.value,
            (event.payload[entry.key]! as num).toInt(),
            '',
          ),
        )
        .toList(growable: false);
  }

  static String _sensingCsv(List<StudyEvent> events) {
    final rows = <String>[
      <String>[
        'event_id',
        'study_day',
        'event_type',
        'source_timestamp',
        'metric',
        'value',
        'unit',
      ].map(_csv).join(','),
    ];
    const sensingTypes = <EventType>{
      EventType.screen,
      EventType.appUsage,
      EventType.steps,
      EventType.battery,
      EventType.connectivity,
    };
    for (final event in events.where(
      (StudyEvent event) => sensingTypes.contains(event.type),
    )) {
      for (final metric in event.payload.entries) {
        final value = metric.value is List<Object?>
            ? (metric.value! as List<Object?>).join('|')
            : metric.value;
        rows.add(
          <Object?>[
            event.id,
            event.studyDay,
            event.type.name,
            event.sourceTime.sourceIso8601,
            metric.key,
            value,
            _unitForMetric(metric.key),
          ].map(_csv).join(','),
        );
      }
    }
    return '${rows.join('\n')}\n';
  }

  static const _labEventTypes = <EventType>{
    EventType.labStarted,
    EventType.labProtocolUpgraded,
    EventType.pss10Submitted,
    EventType.labFirstExperimentEnded,
    EventType.postTaskRatingSubmitted,
    EventType.vasFSubmitted,
    EventType.labExperimentStarted,
    EventType.labExperimentEnded,
    EventType.labEnded,
  };

  static List<Object?> _labBase(StudyEvent event) => <Object?>[
    event.id,
    event.participantId,
    event.deploymentId,
    event.labSessionId,
    event.studyDay,
    event.sourceTime.sourceIso8601,
    event.sourceTime.utcTimestamp.toIso8601String(),
    event.sourceTime.sourceOffsetMinutes,
    event.protocolVersion,
    event.appVersion,
    event.schemaVersion,
  ];

  static const _labHeader = <String>[
    'event_id',
    'participant_id',
    'deployment_id',
    'lab_session_id',
    'study_day',
    'source_timestamp',
    'utc_timestamp',
    'source_offset_minutes',
    'protocol_version',
    'app_version',
    'schema_version',
  ];

  static String _labTimelineCsv(List<StudyEvent> events) {
    final rows = <String>[
      <String>[
        ..._labHeader,
        'event_type',
        'assessment_phase',
        'instrument_version',
        'scoring_version',
      ].map(_csv).join(','),
    ];
    for (final event in events.where(
      (event) => _labEventTypes.contains(event.type),
    )) {
      rows.add(
        <Object?>[
          ..._labBase(event),
          event.type.name,
          event.payload['assessment_phase'],
          event.payload['instrument_version'],
          event.payload['scoring_version'],
        ].map(_csv).join(','),
      );
    }
    return '${rows.join('\n')}\n';
  }

  static String _pss10ResponsesCsv(List<StudyEvent> events) {
    final rows = <String>[
      <String>[
        ..._labHeader,
        'assessment_phase',
        'instrument_version',
        'scoring_version',
        'item_number',
        'item_text',
        'response',
        'response_anchor',
        'reverse_scored',
        'scored_value',
      ].map(_csv).join(','),
    ];
    for (final event in events.where(
      (event) => event.type == EventType.pss10Submitted,
    )) {
      final responses = event.payload['responses'];
      if (responses is! Map<Object?, Object?>) continue;
      for (final item in Pss10Instrument.items) {
        final value = responses[item.number.toString()];
        if (value is! num ||
            !Pss10Instrument.anchors.containsKey(value.toInt())) {
          continue;
        }
        final response = value.toInt();
        rows.add(
          <Object?>[
            ..._labBase(event),
            'preExperiment',
            event.payload['instrument_version'],
            event.payload['scoring_version'],
            item.number,
            item.prompt,
            response,
            Pss10Instrument.anchors[response],
            item.reverseScored,
            item.reverseScored ? 4 - response : response,
          ].map(_csv).join(','),
        );
      }
    }
    return '${rows.join('\n')}\n';
  }

  static String _pss10ScoresCsv(List<StudyEvent> events) {
    final rows = <String>[
      <String>[
        ..._labHeader,
        'assessment_phase',
        'instrument_version',
        'scoring_version',
        'total_score',
        'scale_min',
        'scale_max',
      ].map(_csv).join(','),
    ];
    for (final event in events.where(
      (event) => event.type == EventType.pss10Submitted,
    )) {
      rows.add(
        <Object?>[
          ..._labBase(event),
          'preExperiment',
          event.payload['instrument_version'],
          event.payload['scoring_version'],
          event.payload['total_score'],
          0,
          40,
        ].map(_csv).join(','),
      );
    }
    return '${rows.join('\n')}\n';
  }

  static String _postTaskRatingsCsv(List<StudyEvent> events) {
    final rows = <String>[
      <String>[
        ..._labHeader,
        'task_context',
        'instrument_version',
        'item_number',
        'item_label',
        'item_text',
        'response',
        'response_anchor',
        'scale_min',
        'scale_max',
      ].map(_csv).join(','),
    ];
    for (final event in events.where(
      (event) => event.type == EventType.postTaskRatingSubmitted,
    )) {
      final responses = event.payload['responses'];
      if (responses is! Map<Object?, Object?>) continue;
      for (final item in PostTaskRatingInstrument.items) {
        final value = responses[item.number.toString()];
        if (value is! num ||
            !PostTaskRatingInstrument.anchors.containsKey(value.toInt())) {
          continue;
        }
        final response = value.toInt();
        rows.add(
          <Object?>[
            ..._labBase(event),
            event.payload['task_context'],
            event.payload['instrument_version'],
            item.number,
            item.label,
            item.prompt,
            response,
            PostTaskRatingInstrument.anchors[response],
            0,
            4,
          ].map(_csv).join(','),
        );
      }
    }
    return '${rows.join('\n')}\n';
  }

  static String _vasFResponsesCsv(List<StudyEvent> events) {
    final rows = <String>[
      <String>[
        ..._labHeader,
        'assessment_phase',
        'instrument_version',
        'scoring_version',
        'item_number',
        'domain',
        'left_anchor',
        'right_anchor',
        'response',
        'unit',
      ].map(_csv).join(','),
    ];
    for (final event in events.where(
      (event) => event.type == EventType.vasFSubmitted,
    )) {
      final responses = event.payload['responses'];
      if (responses is! Map<Object?, Object?>) continue;
      for (final item in VasFInstrument.items) {
        final value = responses[item.number.toString()];
        if (value is! num) continue;
        rows.add(
          <Object?>[
            ..._labBase(event),
            event.payload['assessment_phase'],
            event.payload['instrument_version'],
            event.payload['scoring_version'],
            item.number,
            item.domain.name,
            item.leftAnchor,
            item.rightAnchor,
            value.toInt(),
            'points_0_100',
          ].map(_csv).join(','),
        );
      }
    }
    return '${rows.join('\n')}\n';
  }

  static String _vasFScoresCsv(List<StudyEvent> events) {
    final rows = <String>[
      <String>[
        ..._labHeader,
        'assessment_phase',
        'instrument_version',
        'scoring_version',
        'fatigue_score',
        'energy_score',
        'unit',
      ].map(_csv).join(','),
    ];
    for (final event in events.where(
      (event) => event.type == EventType.vasFSubmitted,
    )) {
      rows.add(
        <Object?>[
          ..._labBase(event),
          event.payload['assessment_phase'],
          event.payload['instrument_version'],
          event.payload['scoring_version'],
          event.payload['fatigue_score'],
          event.payload['energy_score'],
          'points_0_100',
        ].map(_csv).join(','),
      );
    }
    return '${rows.join('\n')}\n';
  }

  static String _featureCsv(List<Map<String, Object?>> rows) {
    if (rows.isEmpty) return '';
    final columns = rows.first.keys.toList(growable: false);
    final output = <String>[columns.map(_csv).join(',')];
    for (final row in rows) {
      output.add(columns.map((column) => _csv(row[column])).join(','));
    }
    return '${output.join('\n')}\n';
  }

  static List<Object?> _assessmentBase(StudyEvent event) => <Object?>[
    event.id,
    event.participantId,
    event.deploymentId,
    event.payload['plan_id'],
    event.payload['task_kind'],
    event.payload['attempt_id'],
    event.payload['ordinal_day'] ?? event.studyDay + 8,
    event.payload['relative_day'] ?? event.studyDay,
    event.payload['period'],
    event.sourceTime.sourceIso8601,
    event.sourceTime.utcTimestamp.toIso8601String(),
    event.sourceTime.sourceOffsetMinutes,
    event.schemaVersion,
    event.payload['instrument_version'] ??
        (event.type == EventType.emaSubmitted
            ? 'ema-v${event.schemaVersion}'
            : null),
    event.payload['summary_version'] ?? event.payload['scoring_version'],
  ];

  static const List<String> _assessmentHeader = <String>[
    'event_id',
    'participant_id',
    'deployment_id',
    'battery_id',
    'task_kind',
    'attempt_id',
    'ordinal_day',
    'relative_day',
    'period',
    'source_timestamp',
    'utc_timestamp',
    'source_offset_minutes',
    'schema_version',
    'instrument_version',
    'scoring_version',
  ];

  static String _trialCsv(List<StudyEvent> events, EventType type) {
    final pvt = type == EventType.pvtCompleted;
    final rows = <String>[
      <String>[
        ..._assessmentHeader,
        'trial_index',
        if (pvt) ...<String>[
          'planned_delay_ms',
          'target_onset_monotonic_ms',
          'response_ms',
          'classification',
        ] else ...<String>[
          'condition',
          'target_direction',
          'flanker_direction',
          'stimulus_onset_monotonic_ms',
          'response_ms',
          'correct',
          'omitted',
        ],
        'trial_source_timestamp',
        'trial_utc_timestamp',
        'trial_source_offset_minutes',
      ].map(_csv).join(','),
    ];
    for (final event in events.where((event) => event.type == type)) {
      final trials = event.payload['trials'];
      if (trials is! List<Object?>) continue;
      for (var index = 0; index < trials.length; index++) {
        final trial = (trials[index]! as Map<Object?, Object?>)
            .cast<String, Object?>();
        rows.add(
          <Object?>[
            ..._assessmentBase(event),
            index + 1,
            if (pvt) ...<Object?>[
              trial['delay_ms'],
              trial['target_onset_monotonic_ms'],
              trial['response_ms'],
              trial['classification'],
            ] else ...<Object?>[
              trial['condition'],
              trial['direction'],
              trial['flanker_direction'],
              trial['stimulus_onset_monotonic_ms'],
              trial['response_ms'],
              trial['correct'],
              trial['omitted'],
            ],
            trial['source_timestamp'],
            trial['utc_timestamp'],
            trial['source_offset_minutes'],
          ].map(_csv).join(','),
        );
      }
    }
    return '${rows.join('\n')}\n';
  }

  static String _cbiResponsesCsv(List<StudyEvent> events) {
    final rows = <String>[
      <String>[..._assessmentHeader, 'item_id', 'response'].map(_csv).join(','),
    ];
    for (final event in events.where(
      (event) => event.type == EventType.cbiSSubmitted,
    )) {
      final responses = event.payload['responses'];
      if (responses is! Map<Object?, Object?>) continue;
      final keys = responses.keys.cast<String>().toList()
        ..sort((a, b) => int.parse(a).compareTo(int.parse(b)));
      for (final key in keys) {
        rows.add(
          <Object?>[
            ..._assessmentBase(event),
            'cbi_s_${int.parse(key).toString().padLeft(2, '0')}',
            responses[key],
          ].map(_csv).join(','),
        );
      }
    }
    return '${rows.join('\n')}\n';
  }

  static String _pvtSessionsCsv(List<StudyEvent> events) => _summaryCsv(
    events,
    type: EventType.pvtCompleted,
    extraColumns: const <String>['lapse_threshold_ms', 'presentation'],
    summaryColumns: const <String>[
      'trial_count',
      'valid_response_count',
      'mean_response_ms',
      'median_response_ms',
      'standard_deviation_ms',
      'reciprocal_speed',
      'fastest_10_percent_mean_ms',
      'slowest_10_percent_mean_ms',
      'lapse_count',
      'lapse_rate',
      'false_start_count',
      'omission_count',
    ],
  );

  static String _flankerSessionsCsv(List<StudyEvent> events) => _summaryCsv(
    events,
    type: EventType.flankerCompleted,
    extraColumns: const <String>['seed', 'generator_version'],
    summaryColumns: const <String>[
      'overall_accuracy',
      'congruent_accuracy',
      'incongruent_accuracy',
      'congruent_median_ms',
      'incongruent_median_ms',
      'rt_interference_ms',
      'accuracy_interference',
      'omission_count',
      'excluded_trial_count',
    ],
  );

  static String _cbiScoresCsv(List<StudyEvent> events) => _summaryCsv(
    events,
    type: EventType.cbiSSubmitted,
    extraColumns: const <String>[],
    summaryKey: 'scores',
    summaryColumns: const <String>[
      'primary_refined_total',
      'exploratory_full_total',
      'primary_subscales',
      'exploratory_subscales',
    ],
  );

  static String _summaryCsv(
    List<StudyEvent> events, {
    required EventType type,
    required List<String> extraColumns,
    required List<String> summaryColumns,
    String summaryKey = 'summary',
  }) {
    final rows = <String>[
      <String>[
        ..._assessmentHeader,
        ...extraColumns,
        ...summaryColumns,
      ].map(_csv).join(','),
    ];
    for (final event in events.where((event) => event.type == type)) {
      final summary =
          ((event.payload[summaryKey] ?? const <String, Object?>{})
                  as Map<Object?, Object?>)
              .cast<String, Object?>();
      rows.add(
        <Object?>[
          ..._assessmentBase(event),
          ...extraColumns.map((column) {
            final value = event.payload[column];
            return value is Map<Object?, Object?> || value is List<Object?>
                ? _canonicalJson(value)
                : value;
          }),
          ...summaryColumns.map((column) {
            final value = summary[column];
            return value is Map<Object?, Object?> || value is List<Object?>
                ? _canonicalJson(value)
                : value;
          }),
        ].map(_csv).join(','),
      );
    }
    return '${rows.join('\n')}\n';
  }

  static String _taskAttemptsCsv(List<StudyEvent> events) {
    final rows = <String>[
      <String>[
        ..._assessmentHeader,
        'event_type',
        'payload_json',
      ].map(_csv).join(','),
    ];
    for (final event in events.where(
      (event) =>
          event.type == EventType.taskStarted ||
          event.type == EventType.taskAborted,
    )) {
      rows.add(
        <Object?>[
          ..._assessmentBase(event),
          event.type.name,
          _canonicalJson(event.payload),
        ].map(_csv).join(','),
      );
    }
    return '${rows.join('\n')}\n';
  }

  static String _unitForMetric(String metric) => switch (metric) {
    'level_percent' => 'percent',
    'duration_seconds' => 'seconds',
    'steps_since_reboot' => 'steps',
    _ => '',
  };

  static String _dataDictionaryCsv() {
    final rows = <List<String>>[
      <String>['file', 'column', 'description', 'allowed_values_or_unit'],
      <String>[
        'tables/ema.csv',
        'score',
        'Participant EMA response',
        'schema 1-2: 0-10; schema 3: 1-7',
      ],
      <String>[
        'tables/ema.csv',
        'schema_version',
        'Questionnaire schema used for this response',
        '1, 2, or 3',
      ],
      <String>[
        'tables/pvt_trials.csv',
        'classification',
        'PVT trial outcome',
        'valid when response_ms <= 355; lapse when response_ms > 355; falseStart before target; omission after timeout',
      ],
      <String>[
        'tables/pvt_sessions.csv',
        'summary columns',
        'PVT summary algorithm pvt-summary-v1',
        'Mean/median/population SD and reciprocal speed use valid+lapse response trials; fastest/slowest means use ceil(10%); lapse_rate=lapses/valid_response_count',
      ],
      <String>[
        'tables/flanker_trials.csv',
        'condition',
        'Flanker trial condition',
        'congruent, incongruent',
      ],
      <String>[
        'tables/flanker_sessions.csv',
        'overall_accuracy and condition accuracies',
        'Flanker accuracy formulas',
        'correct trial count / all scored trials in the named set; omissions remain in the denominator',
      ],
      <String>[
        'tables/flanker_sessions.csv',
        'congruent_median_ms and incongruent_median_ms',
        'Flanker latency formulas',
        'median response_ms among correct non-omitted trials in the named condition; 0 when none',
      ],
      <String>[
        'tables/flanker_sessions.csv',
        'rt_interference_ms and accuracy_interference',
        'Flanker interference formulas',
        'rt_interference_ms=incongruent_median_ms-congruent_median_ms; accuracy_interference=congruent_accuracy-incongruent_accuracy',
      ],
      <String>[
        'tables/cbi_s_scores.csv',
        'primary_refined_total',
        'Primary refined 23-item CBI-S score',
        '0-100; responses map 1=0; 2=25; 3=50; 4=75; 5=100; Items 10 and 22 excluded',
      ],
      <String>[
        'tables/cbi_s_scores.csv',
        'exploratory_full_total',
        'Exploratory 25-item CBI-S score',
        '0-100; responses map 1=0; 2=25; 3=50; 4=75; 5=100; Item 10 reverse-scored',
      ],
      <String>[
        'tables/cbi_s_scores.csv',
        'primary_subscales',
        'Mean mapped item score by primary refined CBI-S domain',
        'personal=1-6; study=7,8,9,11,12,13; colleagues=14-19; teachers=20,21,23,24,25',
      ],
      <String>[
        'tables/cbi_s_scores.csv',
        'exploratory_subscales',
        'Mean mapped item score by exploratory CBI-S domain',
        'personal=1-6; study=7-13 with item 10 reverse-scored; colleagues=14-19; teachers=20-25',
      ],
      <String>[
        'tables/task_attempts.csv',
        'payload_json',
        'Task start or abort record',
        'versioned JSON',
      ],
      <String>[
        'tables/sensing.csv',
        'event_type',
        'Privacy-minimized sensing domain',
        'screen, appUsage, steps, battery, connectivity',
      ],
      <String>[
        'tables/sensing.csv',
        'value',
        'Recorded metric value',
        'See unit column',
      ],
      <String>[
        'events/sensing.ndjson',
        'payload.category_source',
        'App-use classification source; android_application_info_v1',
        'Android ApplicationInfo category; other includes undefined, unavailable and unmapped categories, not missing usage duration',
      ],
      <String>[
        'events/coverage.ndjson',
        'payload.background_runtime_provenance and lifecycle fields',
        'dwie_background_lifecycle_v1; process_instance_id, monitor_start_reason, last_task_removed_ms, previous_process_exit_reason, previous_process_exit_timestamp_ms',
        'Diagnostic UUID, initial_process_monitor or explicit_restart_same_process, UTC epoch milliseconds, Android numeric process-exit reason; optional OS diagnostics do not establish uninterrupted collection',
      ],
      <String>[
        'tables/sensing_coverage.csv',
        'screen_coverage_reasons; app_coverage_reasons; step_coverage_reasons',
        'Pipe-separated reasons for conservative coverage states; empty means no listed reason',
        'session_open_at_export is a censored current session; monitor_or_observation_gap indicates uncertain continuity; cached_counter_older_than_10_minutes does not distinguish inactivity from delayed callbacks; allocation_unknown withholds uncertain step timing',
      ],
      <String>[
        'events/sensing.ndjson',
        'sample_kind=counter_checkpoint; step_collection_strategy=step-counter-checkpoints-v1',
        'Cumulative counter checkpoints about once per minute, plus first/reset and explicit drain/stop flushes; all hardware increments remain in the cumulative value',
        'Not individual step timestamps; last_counter_event_ms and counter_event_age_ms expose the underlying callback age; do not compare raw sample counts across versions',
      ],
      <String>[
        'tables/sensing_daily.csv',
        'feature_version',
        'Version of the deterministic sensing feature algorithm',
        'sensing-features-v2',
      ],
      <String>[
        'tables/sensing_daily.csv',
        '*_seconds',
        'Daily duration features, including broad app categories',
        'seconds',
      ],
      <String>[
        'tables/sensing_daily.csv',
        'screen_walking_proxy_seconds',
        'Unsupported: cumulative step samples do not establish walking intervals',
        'null; screen_walking_proxy_supported is false',
      ],
      <String>[
        'tables/sensing_daily.csv',
        'app_*_proportion',
        'Broad category seconds divided by total categorized app-use seconds',
        '0-1; null when total is zero',
      ],
      <String>[
        'tables/sensing.csv',
        'usage_provenance',
        'Only android_usage_events_v2 intervals contribute to derived app-use totals; legacy aggregate rows remain raw only',
        'android_usage_events_v2',
      ],
      <String>[
        'tables/sensing_daily.csv',
        'app_usage_total_seconds',
        'Observed foreground subtotal; zero requires an observed checkpoint. Missing or unverifiable data stays null',
        'seconds; assess app_coverage_state before comparing totals',
      ],
      <String>[
        'events/sensing.ndjson; events/coverage.ndjson; tables/sensing_coverage.csv',
        'native sensing provenance and coverage',
        'Native sensing (1.3.10+16): sensing_provenance=android_sensing_monitor_v1; monitor_run_id and native_sequence identify replay-safe records. Screen state_snapshot is not an unlock. screen_observed_seconds counts native intervals at most 10 minutes within one run; screen_snapshot_count and screen_left_censored_count distinguish periodic observations from complete sessions. Legacy screen coverage does not supply observed duration.',
        'See native sample_kind and monitor boundaries before interpretation',
      ],
      <String>[
        'events/sensing.ndjson; events/coverage.ndjson; tables/sensing_coverage.csv',
        'native sensing provenance and coverage',
        'Native steps: counter_event is an Android cumulative counter callback; counter_snapshot repeats the latest received value. last_counter_event_ms and counter_event_age_ms expose its age. Unchanged counters do not prove no walking; step_stale_snapshot_count marks snapshots older than 10 minutes and makes step coverage partial. Listener epochs, process changes and gaps over 10 minutes are not allocated into daily steps.',
        'See native sample_kind and monitor boundaries before interpretation',
      ],
      <String>[
        'events/sensing.ndjson; events/coverage.ndjson; tables/sensing_coverage.csv',
        'native sensing provenance and coverage',
        'Native heartbeat: 5-minute pulses record registration flags and gap_since_previous_pulse_ms independently of battery. Pending native records are bounded RAM until encrypted commit; process death can lose pending records. Reopen after reboot or Android Stop. Permission alone is not evidence of continuous collection.',
        'See native sample_kind and monitor boundaries before interpretation',
      ],
      <String>[
        'tables/ema_windows.csv',
        'window_date, relative_day, period, status, missed_window, raw_missed_record_count, duplicate_missed_record_count',
        'One row per participant/deployment and intended EMA date/period with recorded events; absent windows are not inferred. A submission takes precedence over a missed log. Historical duplicate missed logs remain unchanged in raw NDJSON and coverage.csv, but count as one missed window here.',
        'missed_window is 0 or 1; raw and duplicate counts describe logging records, not additional missed assessments',
      ],
      <String>[
        'tables/sensing_coverage.csv',
        'screen_gap_count, app_unverifiable_interval_count, app_overlapping_interval_count',
        'Rejected or uncertain intervals excluded from duration totals',
        'count; long screen intervals require a continuous heartbeat chain',
      ],
      <String>[
        'tables/sensing_coverage.csv',
        'step_unallocated_delta and step_hourly_unallocated_delta',
        'Step deltas that cannot be safely assigned across dates or hours; reset baselines and gaps are excluded',
        'steps; absence of paired samples is null, not zero',
      ],
      <String>[
        'tables/sensing_hourly.csv',
        'local_hour',
        'Hour of day in the source device offset',
        '0-23',
      ],
      <String>[
        'tables/sensing_coverage.csv',
        '*_coverage_state',
        'Observed-data completeness marker; does not impute missing data',
        'complete, observed, partial, or missing as applicable',
      ],
      <String>[
        'tables/sensing_coverage.csv',
        'app_switching_supported',
        'Whether category interval fidelity supports app switch/session counts',
        'false for Phase 1 minimized category intervals',
      ],
      <String>[
        'tables/sensing_coverage.csv',
        '*_sample_count and collection_heartbeat_count',
        'Observed samples used to assess phone and sensor coverage',
        'count; zero means none observed for that local day',
      ],
      <String>[
        'tables/pss10_scores.csv',
        'total_score',
        'PSS-10 total from the pre-experiment laboratory assessment only',
        'PSS-10 total: 0-40; items 4, 5, 7, and 8 reverse-scored',
      ],
      <String>[
        'tables/pss10_responses.csv',
        'response and scored_value',
        'Raw PSS-10 response and value after item-key reversal',
        'response 0-4; scored_value 0-4',
      ],
      <String>[
        'tables/vas_f_responses.csv',
        'response',
        'Electronic continuous VAS-F item response',
        'integer points 0-100; anchors retained per item',
      ],
      <String>[
        'tables/post_task_ratings.csv',
        'response',
        'Five raw 0-4 ratings after the first laboratory experiment; no composite score is calculated',
        '0 Not at all; 1 Slightly; 2 Moderately; 3 Very; 4 Extremely',
      ],
      <String>[
        'tables/vas_f_scores.csv',
        'fatigue_score and energy_score',
        'VAS-F fatigue and energy arithmetic means by assessment phase',
        'points 0-100; preExperiment and postExperiment',
      ],
      <String>[
        'tables/lab_timeline.csv',
        'event_type',
        'Ordered supervised laboratory milestones and assessments',
        'labStarted, pss10Submitted, labFirstExperimentEnded, postTaskRatingSubmitted, vasFSubmitted, labExperimentStarted, labExperimentEnded, labEnded',
      ],
    ];
    return '${rows.map((row) => row.map(_csv).join(',')).join('\n')}\n';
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

final class ExportDestinationException implements Exception {
  const ExportDestinationException();
}

final class _EmaAnswer {
  const _EmaAnswer(this.id, this.question, this.score, this.anchor);

  final String id;
  final String question;
  final int score;
  final String anchor;
}

// CPU-heavy derivation, ZIP compression, KDF and verification stay off the UI
// isolate. Only encrypted bytes are ever written to disk.
Future<String> _exportAwayFromUi(
  RepositorySnapshot snapshot,
  String password,
  String directory,
  List<int> salt,
  List<int> nonce,
) => Isolate.run(
  () => StudyExportService(
    exportDirectory: Directory(directory),
    randomBytes: (count) => count == 16 ? salt : nonce,
  )._createExport(snapshot, password: password),
);
