import '../storage/study_repository.dart';
import 'cbi_s_instrument.dart';
import 'cbi_s_scoring.dart';
import 'ema_instrument.dart';
import 'ema_window_identity.dart';
import 'lab_assessment.dart';
import 'pss10_instrument.dart';
import 'post_task_rating_instrument.dart';
import 'study_models.dart';
import 'study_schedule.dart';
import 'task_schedule.dart';
import 'vas_f_instrument.dart';

typedef TimestampProvider = SourceTimestamp Function();
typedef IdProvider = String Function();

final class StudyEngine {
  StudyEngine({
    required this.enrollment,
    required this.protocol,
    required StudyRepository repository,
    required TimestampProvider now,
    required IdProvider newId,
    required this.appVersion,
  }) : _repository = repository,
       _now = now,
       _newId = newId,
       schedule = StudySchedule(enrollment, protocol);

  final Enrollment enrollment;
  final StudyProtocolConfig protocol;
  final StudySchedule schedule;
  final StudyRepository _repository;
  final TimestampProvider _now;
  final IdProvider _newId;
  final String appVersion;
  final List<StudyEvent> _events = <StudyEvent>[];
  final StudyTaskSchedule _taskSchedule = const StudyTaskSchedule();

  bool _initialized = false;
  Future<void>? _markingMissed;
  late int _lastObservedOffset;

  StudySnapshot get snapshot {
    _assertInitialized();
    final currentDay = schedule.relativeDayAt(_now().localCalendarDate);
    return StudySnapshot.fromEvents(_events, currentDay: currentDay);
  }

  String get _labSessionId => 'lab-${enrollment.deploymentId}';

  LabAssessmentState get labAssessment {
    _assertInitialized();
    return LabAssessmentState.fromEvents(
      _events,
      labSessionId: _labSessionId,
      hasFirstExperiment: StudySchema.hasFirstLabExperiment(
        effectiveProtocolVersion,
      ),
    );
  }

  String get effectiveProtocolVersion =>
      StudySchema.hasFirstLabExperiment(enrollment.protocolVersion) ||
          _events.any((event) => event.type == EventType.labProtocolUpgraded)
      ? StudySchema.protocolVersion
      : enrollment.protocolVersion;

  bool get canUpgradeLabProtocol {
    _assertInitialized();
    return enrollment.protocolVersion == '1.4' &&
        effectiveProtocolVersion == '1.4' &&
        labAssessment.stage == LabWorkflowStage.locked &&
        !schedule.labDate.isBefore(_now().localCalendarDate);
  }

  Future<void> upgradeLabProtocol() async {
    _assertInitialized();
    if (!canUpgradeLabProtocol) throw InvalidLabTransitionException();
    await _append(
      EventType.labProtocolUpgraded,
      _now(),
      const <String, Object?>{
        'from_protocol_version': '1.4',
        'to_protocol_version': '1.5',
        'reason': 'first_lab_experiment_and_post_task_rating',
      },
    );
  }

  Future<void> initialize() async {
    await _loadRecordedEvents();
    await _recoverInterruptedTasks();
    await recordClockContextIfChanged();
    await markMissedEmaWindows();
    await completeIfDue();
  }

  /// Headless finalization is not a foreground app restart. The caller owns
  /// reset and idle-sensing leases; only a closed study may add final events.
  Future<void> initializeForFinalArchive() async {
    await _loadRecordedEvents();
    if (schedule.phaseAt(_now().localCalendarDate) != StudyPhase.complete) {
      return;
    }
    await markMissedEmaWindows();
    await completeIfDue();
  }

  Future<void> _loadRecordedEvents() async {
    _events
      ..clear()
      ..addAll(await loadStudyEvents(_repository));
    _lastObservedOffset = _latestOffset() ?? _now().sourceOffsetMinutes;
    _initialized = true;
  }

  Future<void> submitEma(EmaResponse response, {String? attemptId}) async {
    _assertInitialized();
    _validateResponse(response);
    final timestamp = _now();
    final wallClock = timestamp.wallClock;
    final phase = schedule.phaseAt(timestamp.localCalendarDate);
    if (phase == StudyPhase.preStudy || phase == StudyPhase.complete) {
      throw EmaWindowClosedException(response.period);
    }
    final window = schedule.emaWindow(
      timestamp.localCalendarDate,
      response.period,
    );
    if (!window.contains(wallClock)) {
      throw EmaWindowClosedException(response.period);
    }
    final studyDay = schedule.relativeDayAt(timestamp.localCalendarDate);
    final plan = _planFor(timestamp, response.period);
    if (_hasEmaEvent(EventType.emaSubmitted, studyDay, response.period)) {
      throw ImmutableSubmissionException(response.period);
    }
    if (!batteryProgress(response.period).canStart(TaskKind.ema)) {
      throw InvalidTaskOrderException(TaskKind.ema);
    }
    await _append(EventType.emaSubmitted, timestamp, <String, Object?>{
      'date': _dateToken(timestamp.localCalendarDate),
      ..._taskContext(plan, TaskKind.ema),
      'attempt_id': ?attemptId,
      'instrument_version': 'ema-v3',
      'anchors': <String, Object?>{
        for (final question in EmaInstrument.forPeriod(
          response.period,
        ).questions)
          question.id: <String, String>{
            'low': question.lowLabel,
            'high': question.highLabel,
          },
      },
      ...response.toJson(),
    });
  }

  Future<void> saveQuestionnaireDraft(
    EmaPeriod period,
    Map<String, int> scores, {
    String? attemptId,
  }) async {
    _assertInitialized();
    final timestamp = _now();
    final plan = _planFor(timestamp, period);
    await _append(
      EventType.questionnaireDraftSaved,
      timestamp,
      <String, Object?>{
        ..._taskContext(plan, TaskKind.ema),
        'attempt_id': ?attemptId,
        'instrument_version': 'ema-v3',
        'responses': Map<String, int>.from(scores),
      },
    );
  }

  Map<String, int> latestQuestionnaireDraft(EmaPeriod period) {
    _assertInitialized();
    final plan = _planFor(_now(), period);
    for (final event in _events.reversed) {
      if (event.type == EventType.emaSubmitted &&
          event.payload['plan_id'] == plan.id) {
        return <String, int>{};
      }
      if (event.type == EventType.questionnaireDraftSaved &&
          event.payload['plan_id'] == plan.id) {
        final raw = event.payload['responses'];
        if (raw is Map<Object?, Object?>) {
          return raw.map((key, value) => MapEntry(key as String, value as int));
        }
      }
    }
    return <String, int>{};
  }

  Future<void> saveCbiSDraft(
    Map<int, int> responses, {
    String? attemptId,
  }) async {
    final timestamp = _now();
    final plan = _planFor(timestamp, EmaPeriod.evening);
    await _append(
      EventType.questionnaireDraftSaved,
      timestamp,
      <String, Object?>{
        ..._taskContext(plan, TaskKind.cbiS),
        'attempt_id': ?attemptId,
        'instrument_version': CbiSInstrument.instrumentVersion,
        'responses': {
          for (final entry in responses.entries)
            entry.key.toString(): entry.value,
        },
      },
    );
  }

  Map<int, int> latestCbiSDraft() {
    final plan = _planFor(_now(), EmaPeriod.evening);
    for (final event in _events.reversed) {
      if (event.payload['plan_id'] != plan.id ||
          event.payload['task_kind'] != TaskKind.cbiS.name) {
        continue;
      }
      if (event.type == EventType.cbiSSubmitted) {
        return <int, int>{};
      }
      if (event.type == EventType.questionnaireDraftSaved) {
        final raw = event.payload['responses'];
        if (raw is Map<Object?, Object?>) {
          return raw.map(
            (key, value) => MapEntry(int.parse(key as String), value as int),
          );
        }
      }
    }
    return <int, int>{};
  }

  Future<void> submitCbiS(CbiSResponse response, {String? attemptId}) async {
    final timestamp = _now();
    final plan = _planFor(timestamp, EmaPeriod.evening);
    _validateTaskWindow(plan, timestamp);
    if (!BatteryProgress.fromEvents(plan, _events).canStart(TaskKind.cbiS)) {
      throw InvalidTaskOrderException(TaskKind.cbiS);
    }
    final scores = CbiSScorer.score(response.responses);
    await _append(EventType.cbiSSubmitted, timestamp, <String, Object?>{
      ..._taskContext(plan, TaskKind.cbiS),
      'attempt_id': ?attemptId,
      'instrument_version': CbiSInstrument.instrumentVersion,
      'scoring_version': CbiSScorer.scoringVersion,
      'responses': {
        for (final entry in response.responses.entries)
          entry.key.toString(): entry.value,
      },
      'scores': scores.toJson(),
    });
  }

  BatteryProgress batteryProgress(EmaPeriod period) {
    _assertInitialized();
    return BatteryProgress.fromEvents(_planFor(_now(), period), _events);
  }

  Set<String> get completedBatteryIds {
    final completed = <String>{};
    for (var day = 1; day <= 15; day++) {
      for (final period in EmaPeriod.values) {
        final plan = _taskSchedule.planForOrdinal(day, period);
        if (plan.tasks.isNotEmpty &&
            BatteryProgress.fromEvents(plan, _events).isComplete) {
          completed.add(plan.id);
        }
      }
    }
    return Set<String>.unmodifiable(completed);
  }

  Future<String> startTask(TaskKind kind, EmaPeriod period) async {
    _assertInitialized();
    final timestamp = _now();
    final plan = _planFor(timestamp, period);
    _validateTaskWindow(plan, timestamp);
    if (!BatteryProgress.fromEvents(plan, _events).canStart(kind)) {
      throw InvalidTaskOrderException(kind);
    }
    final attemptId = _newId();
    await _append(EventType.taskStarted, timestamp, <String, Object?>{
      ..._taskContext(plan, kind),
      'attempt_id': attemptId,
      ..._taskMetadata(kind),
    });
    return attemptId;
  }

  Future<void> completeTask(
    TaskKind kind,
    EmaPeriod period, {
    required String attemptId,
    required Map<String, Object?> payload,
  }) async {
    _assertInitialized();
    final timestamp = _now();
    final plan = _planFor(timestamp, period);
    _validateAttempt(plan, kind, attemptId);
    final type = switch (kind) {
      TaskKind.pvt => EventType.pvtCompleted,
      TaskKind.flanker => EventType.flankerCompleted,
      TaskKind.cbiS => EventType.cbiSSubmitted,
      TaskKind.ema => throw InvalidTaskOrderException(kind),
    };
    await _append(type, timestamp, <String, Object?>{
      ..._taskContext(plan, kind),
      'attempt_id': attemptId,
      ...payload,
    });
  }

  Future<void> abortTask(
    TaskKind kind,
    EmaPeriod period, {
    required String attemptId,
    required String reason,
  }) async {
    _assertInitialized();
    final timestamp = _now();
    final plan = _planFor(timestamp, period);
    _validateAttempt(plan, kind, attemptId);
    await _append(EventType.taskAborted, timestamp, <String, Object?>{
      ..._taskContext(plan, kind),
      'attempt_id': attemptId,
      ..._taskMetadata(kind),
      'reason': reason,
    });
  }

  Future<void> markMissedEmaWindows() {
    _assertInitialized();
    return _markingMissed ??= _markMissedEmaWindows().whenComplete(
      () => _markingMissed = null,
    );
  }

  Future<void> _markMissedEmaWindows() async {
    final timestamp = _now();
    final today = timestamp.localCalendarDate;
    if (today.isBefore(schedule.startDate)) {
      return;
    }
    final lastDay = today.isAfter(schedule.endDate) ? schedule.endDate : today;
    for (
      var day = schedule.startDate;
      !day.isAfter(lastDay);
      day = day.add(const Duration(days: 1))
    ) {
      final studyDay = schedule.relativeDayAt(day);
      for (final period in EmaPeriod.values) {
        final plan = _taskSchedule.planForOrdinal(
          schedule.ordinalDayAt(day),
          period,
        );
        if (!plan.tasks.contains(TaskKind.ema)) continue;
        final window = schedule.emaWindow(day, period);
        if (!window.closesAt.isBefore(timestamp.wallClock)) {
          continue;
        }
        if (_hasEmaEvent(EventType.emaSubmitted, studyDay, period) ||
            _hasEmaEvent(EventType.emaMissed, studyDay, period)) {
          continue;
        }
        await _append(EventType.emaMissed, timestamp, <String, Object?>{
          'date': _dateToken(day),
          'period': period.name,
          'ordinal_day': schedule.ordinalDayAt(day),
          'relative_day': studyDay,
          'missed_window_version': 'ema-missed-windows-v2',
        });
      }
    }
  }

  Future<void> startLabSession() async {
    _assertInitialized();
    final timestamp = _now();
    if (schedule.phaseAt(timestamp.localCalendarDate) != StudyPhase.lab ||
        labAssessment.stage != LabWorkflowStage.locked) {
      throw InvalidLabTransitionException();
    }
    await _append(
      EventType.labStarted,
      timestamp,
      const <String, Object?>{},
      labSessionId: _labSessionId,
    );
  }

  Future<void> submitLabPss10(Pss10Response response) async {
    _assertInitialized();
    final timestamp = _now();
    if (schedule.phaseAt(timestamp.localCalendarDate) != StudyPhase.lab ||
        labAssessment.stage != LabWorkflowStage.prePss10) {
      throw InvalidLabTransitionException();
    }
    await _append(
      EventType.pss10Submitted,
      timestamp,
      response.toJson(),
      labSessionId: _labSessionId,
    );
  }

  Future<void> endFirstLabExperiment() async {
    _assertInitialized();
    final timestamp = _now();
    if (schedule.phaseAt(timestamp.localCalendarDate) != StudyPhase.lab ||
        labAssessment.stage != LabWorkflowStage.firstExperiment) {
      throw InvalidLabTransitionException();
    }
    await _append(
      EventType.labFirstExperimentEnded,
      timestamp,
      const <String, Object?>{},
      labSessionId: _labSessionId,
    );
  }

  Future<void> submitLabPostTaskRating(PostTaskRatingResponse response) async {
    _assertInitialized();
    final timestamp = _now();
    if (schedule.phaseAt(timestamp.localCalendarDate) != StudyPhase.lab ||
        labAssessment.stage != LabWorkflowStage.postTaskRating) {
      throw InvalidLabTransitionException();
    }
    await _append(
      EventType.postTaskRatingSubmitted,
      timestamp,
      response.toJson(),
      labSessionId: _labSessionId,
    );
  }

  Future<void> submitLabVasF(VasFResponse response) async {
    _assertInitialized();
    final timestamp = _now();
    final expectedStage = response.phase == LabAssessmentPhase.preExperiment
        ? LabWorkflowStage.preVasF
        : LabWorkflowStage.postVasF;
    if (schedule.phaseAt(timestamp.localCalendarDate) != StudyPhase.lab ||
        labAssessment.stage != expectedStage) {
      throw InvalidLabTransitionException();
    }
    await _append(
      EventType.vasFSubmitted,
      timestamp,
      response.toJson(),
      labSessionId: _labSessionId,
    );
    if (response.phase == LabAssessmentPhase.preExperiment) {
      await _append(
        EventType.labExperimentStarted,
        timestamp,
        const <String, Object?>{},
        labSessionId: _labSessionId,
      );
    } else {
      await endLabSession();
    }
  }

  Future<void> endLabExperiment() async {
    _assertInitialized();
    final timestamp = _now();
    if (schedule.phaseAt(timestamp.localCalendarDate) != StudyPhase.lab ||
        labAssessment.stage != LabWorkflowStage.experiment) {
      throw InvalidLabTransitionException();
    }
    await _append(
      EventType.labExperimentEnded,
      timestamp,
      const <String, Object?>{},
      labSessionId: _labSessionId,
    );
  }

  Future<void> endLabSession() async {
    _assertInitialized();
    final timestamp = _now();
    if (schedule.phaseAt(timestamp.localCalendarDate) != StudyPhase.lab ||
        labAssessment.stage != LabWorkflowStage.postVasF ||
        !_events.any(
          (event) =>
              event.type == EventType.vasFSubmitted &&
              event.payload['assessment_phase'] ==
                  LabAssessmentPhase.postExperiment.name,
        )) {
      throw InvalidLabTransitionException();
    }
    await _append(
      EventType.labEnded,
      timestamp,
      const <String, Object?>{},
      labSessionId: _labSessionId,
    );
  }

  Future<void> saveLabQuestionnaireDraft({
    required String instrument,
    required LabAssessmentPhase phase,
    required Map<int, int> responses,
  }) async {
    _assertInitialized();
    final timestamp = _now();
    if (schedule.phaseAt(timestamp.localCalendarDate) != StudyPhase.lab) {
      throw InvalidLabTransitionException();
    }
    await _append(
      EventType.labQuestionnaireDraftSaved,
      timestamp,
      <String, Object?>{
        'instrument': instrument,
        'assessment_phase': phase.name,
        'responses': <String, int>{
          for (final entry in responses.entries)
            entry.key.toString(): entry.value,
        },
      },
      labSessionId: _labSessionId,
    );
  }

  Map<int, int> latestLabQuestionnaireDraft({
    required String instrument,
    required LabAssessmentPhase phase,
  }) {
    _assertInitialized();
    for (final event in _events.reversed) {
      final sameSubmission =
          (instrument == Pss10Instrument.instrumentVersion &&
              event.type == EventType.pss10Submitted) ||
          (instrument == PostTaskRatingInstrument.instrumentVersion &&
              event.type == EventType.postTaskRatingSubmitted) ||
          (instrument == VasFInstrument.instrumentVersion &&
              event.type == EventType.vasFSubmitted &&
              event.payload['assessment_phase'] == phase.name);
      if (sameSubmission) return <int, int>{};
      if (event.type == EventType.labQuestionnaireDraftSaved &&
          event.payload['instrument'] == instrument &&
          event.payload['assessment_phase'] == phase.name) {
        final raw = event.payload['responses'];
        if (raw is Map<Object?, Object?>) {
          return raw.map(
            (key, value) => MapEntry(int.parse(key as String), value as int),
          );
        }
      }
    }
    return <int, int>{};
  }

  Future<void> recordClockContextIfChanged() async {
    _assertInitialized();
    final timestamp = _now();
    if (timestamp.sourceOffsetMinutes == _lastObservedOffset) {
      return;
    }
    final previous = _lastObservedOffset;
    _lastObservedOffset = timestamp.sourceOffsetMinutes;
    await _append(EventType.clockContextChanged, timestamp, <String, Object?>{
      'previous_offset_minutes': previous,
      'new_offset_minutes': timestamp.sourceOffsetMinutes,
    });
  }

  Future<void> completeIfDue() async {
    _assertInitialized();
    final timestamp = _now();
    if (schedule.phaseAt(timestamp.localCalendarDate) != StudyPhase.complete ||
        snapshot.isComplete) {
      return;
    }
    await _append(
      EventType.studyCompleted,
      timestamp,
      const <String, Object?>{},
    );
  }

  Future<void> _append(
    EventType type,
    SourceTimestamp timestamp,
    Map<String, Object?> payload, {
    String? labSessionId,
  }) async {
    final effectiveEnrollment =
        effectiveProtocolVersion == enrollment.protocolVersion
        ? enrollment
        : Enrollment(
            participantId: enrollment.participantId,
            labDate: enrollment.labDate,
            protocolVersion: effectiveProtocolVersion,
            deploymentId: enrollment.deploymentId,
            enrolledAt: enrollment.enrolledAt,
          );
    final event = StudyEvent.create(
      id: _newId(),
      enrollment: effectiveEnrollment,
      type: type,
      sourceTime: timestamp,
      appVersion: appVersion,
      payload: payload,
      labSessionId: labSessionId,
      schemaVersion: protocol.schemaVersion,
    );
    await _repository.append(event);
    _events.add(event);
  }

  BatteryPlan _planFor(SourceTimestamp timestamp, EmaPeriod period) =>
      _taskSchedule.planForOrdinal(
        schedule.ordinalDayAt(timestamp.localCalendarDate),
        period,
      );

  Map<String, Object?> _taskContext(BatteryPlan plan, TaskKind kind) =>
      <String, Object?>{
        'plan_id': plan.id,
        'ordinal_day': plan.ordinalDay,
        'relative_day': plan.relativeDay,
        'period': plan.period.name,
        'task_kind': kind.name,
      };

  Map<String, Object?> _taskMetadata(TaskKind kind) => switch (kind) {
    TaskKind.ema => const <String, Object?>{
      'instrument_version': 'ema-v3',
      'scoring_version': 'not_applicable',
    },
    TaskKind.pvt => const <String, Object?>{
      'instrument_version': 'pvt-b-v1',
      'scoring_version': 'pvt-summary-v1',
    },
    TaskKind.flanker => const <String, Object?>{
      'instrument_version': 'flanker-v1',
      'scoring_version': 'flanker-summary-v1',
    },
    TaskKind.cbiS => const <String, Object?>{
      'instrument_version': CbiSInstrument.instrumentVersion,
      'scoring_version': CbiSScorer.scoringVersion,
    },
  };

  void _validateTaskWindow(BatteryPlan plan, SourceTimestamp timestamp) {
    if (!plan.tasks.contains(
          BatteryProgress.fromEvents(plan, _events).nextTask,
        ) ||
        !schedule
            .emaWindow(timestamp.localCalendarDate, plan.period)
            .contains(timestamp.wallClock)) {
      throw InvalidTaskOrderException(
        BatteryProgress.fromEvents(plan, _events).nextTask ?? TaskKind.ema,
      );
    }
  }

  void _validateAttempt(BatteryPlan plan, TaskKind kind, String attemptId) {
    final started = _events.any(
      (event) =>
          event.type == EventType.taskStarted &&
          event.payload['plan_id'] == plan.id &&
          event.payload['task_kind'] == kind.name &&
          event.payload['attempt_id'] == attemptId,
    );
    final ended = _events.any(
      (event) =>
          event.payload['attempt_id'] == attemptId &&
          event.type != EventType.taskStarted,
    );
    if (!started ||
        ended ||
        !BatteryProgress.fromEvents(plan, _events).canStart(kind)) {
      throw InvalidTaskOrderException(kind);
    }
  }

  Future<void> _recoverInterruptedTasks() async {
    final started = _events
        .where((event) => event.type == EventType.taskStarted)
        .toList(growable: false);
    for (final event in started) {
      final attemptId = event.payload['attempt_id'];
      if (attemptId is! String) continue;
      final ended = _events.any(
        (candidate) =>
            candidate.type != EventType.taskStarted &&
            candidate.payload['attempt_id'] == attemptId,
      );
      if (ended) continue;
      await _append(EventType.taskAborted, _now(), <String, Object?>{
        ...event.payload,
        'reason': 'app_restarted',
      });
    }
  }

  int? _latestOffset() {
    if (_events.isEmpty) {
      return null;
    }
    return _events.last.sourceTime.sourceOffsetMinutes;
  }

  bool _hasEmaEvent(EventType type, int studyDay, EmaPeriod period) =>
      _events.any((event) {
        if (event.type != type ||
            event.deploymentId != enrollment.deploymentId ||
            event.participantId != enrollment.participantId) {
          return false;
        }
        final window = EmaWindowIdentity.fromEvent(event, enrollment.labDate);
        return window?.relativeDay == studyDay && window?.period == period.name;
      });

  static void _validateResponse(EmaResponse response) {
    final expected = EmaInstrument.forPeriod(
      response.period,
    ).questions.map((EmaQuestion question) => question.id).toSet();
    final actual = response.scores.keys.toSet();
    if (actual.difference(expected).isNotEmpty ||
        expected.difference(actual).isNotEmpty ||
        response.scores.values.any((int value) => value < 1 || value > 7)) {
      throw const InvalidEmaResponseException();
    }
  }

  static String _dateToken(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  void _assertInitialized() {
    if (!_initialized) {
      throw StateError('Study engine is not initialized.');
    }
  }
}

final class StudySnapshot {
  const StudySnapshot({
    required this.completedEmaPeriods,
    required this.labStarted,
    required this.labEnded,
    required this.isComplete,
  });

  factory StudySnapshot.fromEvents(
    List<StudyEvent> events, {
    required int currentDay,
  }) {
    final completed = events
        .where(
          (StudyEvent event) =>
              event.type == EventType.emaSubmitted &&
              event.studyDay == currentDay,
        )
        .map(
          (StudyEvent event) =>
              EmaPeriod.values.byName(event.payload['period']! as String),
        )
        .toSet();
    return StudySnapshot(
      completedEmaPeriods: Set<EmaPeriod>.unmodifiable(completed),
      labStarted: events.any(
        (StudyEvent event) => event.type == EventType.labStarted,
      ),
      labEnded: events.any(
        (StudyEvent event) => event.type == EventType.labEnded,
      ),
      isComplete: events.any(
        (StudyEvent event) => event.type == EventType.studyCompleted,
      ),
    );
  }

  final Set<EmaPeriod> completedEmaPeriods;
  final bool labStarted;
  final bool labEnded;
  final bool isComplete;
}

final class InvalidEmaResponseException implements Exception {
  const InvalidEmaResponseException();
}

final class EmaWindowClosedException implements Exception {
  const EmaWindowClosedException(this.period);

  final EmaPeriod period;
}

final class ImmutableSubmissionException implements Exception {
  const ImmutableSubmissionException(this.period);

  final EmaPeriod period;
}

final class InvalidLabTransitionException extends StateError {
  InvalidLabTransitionException()
    : super('The requested laboratory transition is not allowed.');
}

final class InvalidTaskOrderException implements Exception {
  const InvalidTaskOrderException(this.task);

  final TaskKind task;
}
