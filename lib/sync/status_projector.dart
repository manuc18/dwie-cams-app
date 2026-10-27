import '../sensing/sensing_service.dart';
import '../storage/study_repository.dart';
import '../study/study_models.dart';
import '../study/study_schedule.dart';
import '../study/task_schedule.dart';
import 'status_v1.dart';

/// [now] uses the phone's local calendar, just as the study engine does.
/// Only a projection on the phone can mark a closed window missed.
StatusV1 projectStatus(
  RepositorySnapshot snapshot,
  DateTime now,
  CollectionHealth health,
  Map<PermissionKind, PermissionState> permissions,
  int revision, {
  String appVersion = const String.fromEnvironment(
    'FLUTTER_BUILD_NAME',
    defaultValue: '1.3.6',
  ),
}) {
  final enrollment = snapshot.enrollment;
  final protocol = snapshot.protocol;
  if (enrollment == null || protocol == null) {
    throw StateError('Status requires an enrolled study.');
  }
  if (revision < 1 || revision > 9007199254740991) {
    throw ArgumentError.value(
      revision,
      'revision',
      'Must be a positive safe integer',
    );
  }
  final schedule = StudySchedule(enrollment, protocol);
  final phase = schedule.phaseAt(now);
  final events = snapshot.events
      .where(
        (event) =>
            event.participantId == enrollment.participantId &&
            event.deploymentId == enrollment.deploymentId,
      )
      .toList();
  final effectiveProtocolVersion =
      StudySchema.hasFirstLabExperiment(enrollment.protocolVersion) ||
          events.any((event) => event.type == EventType.labProtocolUpgraded)
      ? StudySchema.protocolVersion
      : enrollment.protocolVersion;
  final tasks = <StatusTask>[];
  for (var day = 1; day <= 15; day++) {
    // Calendar construction preserves wall-clock windows across DST boundaries.
    final date = DateTime(
      enrollment.labDate.year,
      enrollment.labDate.month,
      enrollment.labDate.day + day - 8,
    );
    for (final period in EmaPeriod.values) {
      final plan = const StudyTaskSchedule().planForOrdinal(day, period);
      final window = schedule.emaWindow(date, period);
      for (final kind in plan.tasks) {
        final completed = events.any(
          (event) =>
              event.studyDay == day - 8 &&
              (event.payload['period'] == period.name ||
                  event.payload['plan_id'] == plan.id) &&
              event.type ==
                  switch (kind) {
                    TaskKind.ema => EventType.emaSubmitted,
                    TaskKind.pvt => EventType.pvtCompleted,
                    TaskKind.flanker => EventType.flankerCompleted,
                    TaskKind.cbiS => EventType.cbiSSubmitted,
                  },
        );
        final missed =
            kind == TaskKind.ema &&
            events.any(
              (event) =>
                  event.type == EventType.emaMissed &&
                  event.payload['period'] == period.name &&
                  (event.payload['ordinal_day'] == day ||
                      event.payload['relative_day'] == day - 8),
            );
        tasks.add(
          StatusTask(
            day: day,
            period: StatusTaskPeriod.values.byName(period.name),
            kind: StatusTaskKind.values.byName(kind.name),
            state: completed
                ? StatusTaskState.completed
                : missed
                ? StatusTaskState.missed
                : _windowState(now, window.opensAt, window.closesAt),
          ),
        );
      }
    }
    if (day == 8) {
      for (final kind in [
        StatusTaskKind.pss10Pre,
        if (StudySchema.hasFirstLabExperiment(effectiveProtocolVersion))
          StatusTaskKind.postTaskRating,
        StatusTaskKind.vasFPre,
        StatusTaskKind.vasFPost,
        StatusTaskKind.labSession,
      ]) {
        final completed = events.any(
          (event) =>
              event.studyDay == 0 &&
              switch (kind) {
                StatusTaskKind.pss10Pre =>
                  event.type == EventType.pss10Submitted,
                StatusTaskKind.postTaskRating =>
                  event.type == EventType.postTaskRatingSubmitted,
                StatusTaskKind.vasFPre =>
                  event.type == EventType.vasFSubmitted &&
                      event.payload['assessment_phase'] == 'preExperiment',
                StatusTaskKind.vasFPost =>
                  event.type == EventType.vasFSubmitted &&
                      event.payload['assessment_phase'] == 'postExperiment',
                StatusTaskKind.labSession => event.type == EventType.labEnded,
                _ => false,
              },
        );
        final nextDay = DateTime(date.year, date.month, date.day + 1);
        tasks.add(
          StatusTask(
            day: 8,
            period: StatusTaskPeriod.lab,
            kind: kind,
            state: completed
                ? StatusTaskState.completed
                : now.isBefore(date)
                ? StatusTaskState.notYetDue
                : now.isBefore(nextDay)
                ? StatusTaskState.due
                : StatusTaskState.missed,
          ),
        );
      }
    }
  }
  return StatusV1(
    participantId: enrollment.participantId,
    deploymentId: enrollment.deploymentId,
    protocolVersion: effectiveProtocolVersion,
    appVersion: appVersion,
    revision: revision,
    sourceAt: now,
    phase: phase,
    studyDay: phase == StudyPhase.preStudy || phase == StudyPhase.complete
        ? null
        : schedule.ordinalDayAt(now),
    tasks: tasks,
    collectionState: health.state,
    permissionHealth: permissions,
  );
}

StatusTaskState _windowState(DateTime now, DateTime opens, DateTime closes) =>
    now.isBefore(opens)
    ? StatusTaskState.notYetDue
    : now.isAfter(closes)
    ? StatusTaskState.missed
    : StatusTaskState.due;
