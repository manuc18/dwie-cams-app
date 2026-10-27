import 'dart:convert';

enum StudyPhase { preStudy, baseline, lab, followUp, complete }

enum EmaPeriod { morning, evening }

abstract final class StudySchema {
  static const currentVersion = 4;
  static const protocolVersion = '1.5';

  static bool hasFirstLabExperiment(String version) {
    final parts = RegExp(r'^(\d+)\.(\d+)$').firstMatch(version);
    if (parts == null) return false;
    final major = int.parse(parts.group(1)!);
    final minor = int.parse(parts.group(2)!);
    return major > 1 || (major == 1 && minor >= 5);
  }
}

final class Enrollment {
  const Enrollment({
    required this.participantId,
    required this.labDate,
    required this.protocolVersion,
    required this.deploymentId,
    required this.enrolledAt,
  });

  static final RegExp _participantIdPattern = RegExp(r'^DWIE-P\d{3}$');

  final String participantId;
  final DateTime labDate;
  final String protocolVersion;
  final String deploymentId;
  final DateTime enrolledAt;

  static bool isValidParticipantId(String value) =>
      _participantIdPattern.hasMatch(value);

  Map<String, Object?> toJson() => <String, Object?>{
    'participant_id': participantId,
    'lab_date': labDate.toIso8601String(),
    'protocol_version': protocolVersion,
    'deployment_id': deploymentId,
    'enrolled_at': enrolledAt.toIso8601String(),
  };

  factory Enrollment.fromJson(Map<String, Object?> json) => Enrollment(
    participantId: json['participant_id']! as String,
    labDate: DateTime.parse(json['lab_date']! as String),
    protocolVersion: json['protocol_version']! as String,
    deploymentId: json['deployment_id']! as String,
    enrolledAt: DateTime.parse(json['enrolled_at']! as String),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Enrollment &&
          participantId == other.participantId &&
          labDate == other.labDate &&
          protocolVersion == other.protocolVersion &&
          deploymentId == other.deploymentId &&
          enrolledAt == other.enrolledAt;

  @override
  int get hashCode => Object.hash(
    participantId,
    labDate,
    protocolVersion,
    deploymentId,
    enrolledAt,
  );
}

final class StudyTime {
  const StudyTime(this.hour, this.minute)
    : assert(hour >= 0 && hour <= 23),
      assert(minute >= 0 && minute <= 59);

  final int hour;
  final int minute;

  Map<String, Object?> toJson() => <String, Object?>{
    'hour': hour,
    'minute': minute,
  };

  factory StudyTime.fromJson(Map<String, Object?> json) =>
      StudyTime(json['hour']! as int, json['minute']! as int);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StudyTime && hour == other.hour && minute == other.minute;

  @override
  int get hashCode => Object.hash(hour, minute);
}

final class StudyProtocolConfig {
  const StudyProtocolConfig({
    required this.baselineDays,
    required this.followUpDays,
    required this.morningStart,
    required this.morningEnd,
    required this.eveningStart,
    required this.eveningEnd,
    required this.schemaVersion,
  });

  const StudyProtocolConfig.phase1()
    : baselineDays = 7,
      followUpDays = 7,
      morningStart = const StudyTime(7, 0),
      morningEnd = const StudyTime(11, 0),
      eveningStart = const StudyTime(18, 0),
      eveningEnd = const StudyTime(22, 0),
      schemaVersion = StudySchema.currentVersion;

  final int baselineDays;
  final int followUpDays;
  final StudyTime morningStart;
  final StudyTime morningEnd;
  final StudyTime eveningStart;
  final StudyTime eveningEnd;
  final int schemaVersion;

  Map<String, Object?> toJson() => <String, Object?>{
    'baseline_days': baselineDays,
    'follow_up_days': followUpDays,
    'morning_start': morningStart.toJson(),
    'morning_end': morningEnd.toJson(),
    'evening_start': eveningStart.toJson(),
    'evening_end': eveningEnd.toJson(),
    'schema_version': schemaVersion,
  };

  factory StudyProtocolConfig.fromJson(
    Map<String, Object?> json,
  ) => StudyProtocolConfig(
    baselineDays: json['baseline_days']! as int,
    followUpDays: json['follow_up_days']! as int,
    morningStart: StudyTime.fromJson(
      (json['morning_start']! as Map<Object?, Object?>).cast<String, Object?>(),
    ),
    morningEnd: StudyTime.fromJson(
      (json['morning_end']! as Map<Object?, Object?>).cast<String, Object?>(),
    ),
    eveningStart: StudyTime.fromJson(
      (json['evening_start']! as Map<Object?, Object?>).cast<String, Object?>(),
    ),
    eveningEnd: StudyTime.fromJson(
      (json['evening_end']! as Map<Object?, Object?>).cast<String, Object?>(),
    ),
    schemaVersion: (json['schema_version'] as num?)?.toInt() ?? 1,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StudyProtocolConfig &&
          baselineDays == other.baselineDays &&
          followUpDays == other.followUpDays &&
          morningStart == other.morningStart &&
          morningEnd == other.morningEnd &&
          eveningStart == other.eveningStart &&
          eveningEnd == other.eveningEnd &&
          schemaVersion == other.schemaVersion;

  @override
  int get hashCode => Object.hash(
    baselineDays,
    followUpDays,
    morningStart,
    morningEnd,
    eveningStart,
    eveningEnd,
    schemaVersion,
  );
}

final class EmaWindow {
  const EmaWindow({required this.opensAt, required this.closesAt});

  final DateTime opensAt;
  final DateTime closesAt;

  bool contains(DateTime instant) =>
      !instant.isBefore(opensAt) && !instant.isAfter(closesAt);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EmaWindow &&
          opensAt == other.opensAt &&
          closesAt == other.closesAt;

  @override
  int get hashCode => Object.hash(opensAt, closesAt);
}

final class SourceTimestamp {
  const SourceTimestamp({
    required this.sourceIso8601,
    required this.sourceOffsetMinutes,
    required this.utcTimestamp,
  });

  factory SourceTimestamp.parse(String sourceIso8601) {
    final match = RegExp(r'([+-])(\d{2}):(\d{2})$').firstMatch(sourceIso8601);
    final isUtc = sourceIso8601.endsWith('Z');
    if (match == null && !isUtc) {
      throw FormatException('Source timestamp must include a UTC offset.');
    }
    final sign = match?.group(1) == '-' ? -1 : 1;
    final hours = int.tryParse(match?.group(2) ?? '0') ?? 0;
    final minutes = int.tryParse(match?.group(3) ?? '0') ?? 0;
    return SourceTimestamp(
      sourceIso8601: sourceIso8601,
      sourceOffsetMinutes: sign * (hours * 60 + minutes),
      utcTimestamp: DateTime.parse(sourceIso8601).toUtc(),
    );
  }

  factory SourceTimestamp.fromDateTime(DateTime value) {
    final local = value.toLocal();
    final offset = local.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final absoluteMinutes = offset.inMinutes.abs();
    final hours = (absoluteMinutes ~/ 60).toString().padLeft(2, '0');
    final minutes = (absoluteMinutes % 60).toString().padLeft(2, '0');
    final localWithoutOffset = local.toIso8601String();
    return SourceTimestamp.parse('$localWithoutOffset$sign$hours:$minutes');
  }

  final String sourceIso8601;
  final int sourceOffsetMinutes;
  final DateTime utcTimestamp;

  DateTime get localCalendarDate {
    final date = sourceIso8601
        .substring(0, 10)
        .split('-')
        .map(int.parse)
        .toList();
    return DateTime(date[0], date[1], date[2]);
  }

  DateTime get wallClock {
    final value = sourceIso8601.length >= 19
        ? sourceIso8601.substring(0, 19)
        : sourceIso8601;
    return DateTime.parse(value);
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'source_timestamp': sourceIso8601,
    'source_offset_minutes': sourceOffsetMinutes,
    'utc_timestamp': utcTimestamp.toIso8601String(),
  };

  factory SourceTimestamp.fromJson(Map<String, Object?> json) =>
      SourceTimestamp(
        sourceIso8601: json['source_timestamp']! as String,
        sourceOffsetMinutes: json['source_offset_minutes']! as int,
        utcTimestamp: DateTime.parse(json['utc_timestamp']! as String).toUtc(),
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SourceTimestamp &&
          sourceIso8601 == other.sourceIso8601 &&
          sourceOffsetMinutes == other.sourceOffsetMinutes &&
          utcTimestamp == other.utcTimestamp;

  @override
  int get hashCode =>
      Object.hash(sourceIso8601, sourceOffsetMinutes, utcTimestamp);
}

enum EventType {
  setupCompleted,
  emaSubmitted,
  emaMissed,
  taskStarted,
  taskAborted,
  questionnaireDraftSaved,
  pvtCompleted,
  flankerCompleted,
  cbiSSubmitted,
  labStarted,
  labProtocolUpgraded,
  labQuestionnaireDraftSaved,
  pss10Submitted,
  labFirstExperimentEnded,
  postTaskRatingSubmitted,
  vasFSubmitted,
  labExperimentStarted,
  labExperimentEnded,
  labEnded,
  studyCompleted,
  clockContextChanged,
  permissionChanged,
  collectionHealth,
  screen,
  appUsage,
  steps,
  battery,
  connectivity,
}

final class EmaResponse {
  EmaResponse({required this.period, required Map<String, int> scores})
    : scores = Map<String, int>.unmodifiable(scores);

  final EmaPeriod period;
  final Map<String, int> scores;

  Map<String, Object?> toJson() => <String, Object?>{
    'period': period.name,
    'responses': scores,
  };
}

final class StudyEvent {
  const StudyEvent({
    required this.id,
    required this.participantId,
    required this.deploymentId,
    required this.studyDay,
    required this.phase,
    required this.type,
    required this.sourceTime,
    required this.protocolVersion,
    required this.appVersion,
    required this.schemaVersion,
    required this.payload,
    this.labSessionId,
  });

  factory StudyEvent.create({
    required String id,
    required Enrollment enrollment,
    required EventType type,
    required SourceTimestamp sourceTime,
    required String appVersion,
    required Map<String, Object?> payload,
    String? labSessionId,
    int schemaVersion = StudySchema.currentVersion,
  }) {
    final labDate = DateTime(
      enrollment.labDate.year,
      enrollment.labDate.month,
      enrollment.labDate.day,
    );
    final sourceDate = sourceTime.localCalendarDate;
    final studyDay = sourceDate.difference(labDate).inDays;
    final phase = switch (studyDay) {
      < -7 => StudyPhase.preStudy,
      < 0 => StudyPhase.baseline,
      0 => StudyPhase.lab,
      <= 7 => StudyPhase.followUp,
      _ => StudyPhase.complete,
    };
    return StudyEvent(
      id: id,
      participantId: enrollment.participantId,
      deploymentId: enrollment.deploymentId,
      studyDay: studyDay,
      phase: phase,
      type: type,
      sourceTime: sourceTime,
      protocolVersion: enrollment.protocolVersion,
      appVersion: appVersion,
      schemaVersion: schemaVersion,
      payload: Map<String, Object?>.unmodifiable(payload),
      labSessionId: labSessionId,
    );
  }

  final String id;
  final String participantId;
  final String deploymentId;
  final String? labSessionId;
  final int studyDay;
  final StudyPhase phase;
  final EventType type;
  final SourceTimestamp sourceTime;
  final String protocolVersion;
  final String appVersion;
  final int schemaVersion;
  final Map<String, Object?> payload;

  Map<String, Object?> toJson() => <String, Object?>{
    'event_id': id,
    'participant_id': participantId,
    'deployment_id': deploymentId,
    if (labSessionId != null) 'lab_session_id': labSessionId,
    'study_day': studyDay,
    'phase': phase.name,
    'event_type': type.name,
    ...sourceTime.toJson(),
    'protocol_version': protocolVersion,
    'app_version': appVersion,
    'schema_version': schemaVersion,
    'payload': payload,
  };

  factory StudyEvent.fromJson(Map<String, Object?> json) => StudyEvent(
    id: json['event_id']! as String,
    participantId: json['participant_id']! as String,
    deploymentId: json['deployment_id']! as String,
    labSessionId: json['lab_session_id'] as String?,
    studyDay: json['study_day']! as int,
    phase: StudyPhase.values.byName(json['phase']! as String),
    type: EventType.values.byName(json['event_type']! as String),
    sourceTime: SourceTimestamp.fromJson(json),
    protocolVersion: json['protocol_version']! as String,
    appVersion: json['app_version']! as String,
    schemaVersion: (json['schema_version'] as num?)?.toInt() ?? 1,
    payload: Map<String, Object?>.unmodifiable(
      (json['payload']! as Map<Object?, Object?>).cast<String, Object?>(),
    ),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StudyEvent && jsonEncode(toJson()) == jsonEncode(other.toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}
