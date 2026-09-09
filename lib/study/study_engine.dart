import '../storage/study_repository.dart';
import 'study_models.dart';
import 'study_schedule.dart';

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

  bool _initialized = false;
  late int _lastObservedOffset;

  StudySnapshot get snapshot {
    _assertInitialized();
    final currentDay = schedule.relativeDayAt(_now().localCalendarDate);
    return StudySnapshot.fromEvents(_events, currentDay: currentDay);
  }

  Future<void> initialize() async {
    _events
      ..clear()
      ..addAll(await _repository.events());
    _lastObservedOffset = _latestOffset() ?? _now().sourceOffsetMinutes;
    _initialized = true;
    await recordClockContextIfChanged();
    await markMissedEmaWindows();
    await completeIfDue();
  }

  Future<void> submitEma(EmaResponse response) async {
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
    if (_hasEmaEvent(EventType.emaSubmitted, studyDay, response.period)) {
      throw ImmutableSubmissionException(response.period);
    }
    await _append(EventType.emaSubmitted, timestamp, <String, Object?>{
      'date': _dateToken(timestamp.localCalendarDate),
      ...response.toJson(),
    });
  }

  Future<void> markMissedEmaWindows() async {
    _assertInitialized();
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
        });
      }
    }
  }

  Future<void> startLabSession() async {
    _assertInitialized();
    final timestamp = _now();
    final current = snapshot;
    if (schedule.phaseAt(timestamp.localCalendarDate) != StudyPhase.lab ||
        current.labStarted) {
      throw const InvalidLabTransitionException();
    }
    await _append(
      EventType.labStarted,
      timestamp,
      const <String, Object?>{},
      labSessionId: 'lab-${enrollment.deploymentId}',
    );
  }

  Future<void> endLabSession() async {
    _assertInitialized();
    final timestamp = _now();
    final current = snapshot;
    if (schedule.phaseAt(timestamp.localCalendarDate) != StudyPhase.lab ||
        !current.labStarted ||
        current.labEnded) {
      throw const InvalidLabTransitionException();
    }
    await _append(
      EventType.labEnded,
      timestamp,
      const <String, Object?>{},
      labSessionId: 'lab-${enrollment.deploymentId}',
    );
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
    final event = StudyEvent.create(
      id: _newId(),
      enrollment: enrollment,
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

  int? _latestOffset() {
    if (_events.isEmpty) {
      return null;
    }
    return _events.last.sourceTime.sourceOffsetMinutes;
  }

  bool _hasEmaEvent(EventType type, int studyDay, EmaPeriod period) =>
      _events.any(
        (StudyEvent event) =>
            event.type == type &&
            event.studyDay == studyDay &&
            event.payload['period'] == period.name,
      );

  static void _validateResponse(EmaResponse response) {
    final values = <int>[
      response.fatigue,
      response.stress,
      response.workload,
      if (response.sleepQuality != null) response.sleepQuality!,
    ];
    if (values.any((int value) => value < 0 || value > 10)) {
      throw const InvalidEmaResponseException();
    }
    final validSleep =
        response.sleepQuality != null ||
        (response.period == EmaPeriod.evening && response.sleepNotApplicable);
    if (!validSleep ||
        (response.sleepQuality != null && response.sleepNotApplicable)) {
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

final class InvalidLabTransitionException implements Exception {
  const InvalidLabTransitionException();
}
