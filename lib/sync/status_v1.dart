import '../sensing/sensing_service.dart';
import '../study/study_models.dart';

enum StatusTaskState { notYetDue, due, completed, missed }

enum StatusTaskKind {
  ema,
  pvt,
  flanker,
  cbiS,
  pss10Pre,
  postTaskRating,
  vasFPre,
  vasFPost,
  labSession,
}

enum StatusTaskPeriod { morning, evening, lab }

/// Explicit allowlist: no event payload, health message, or result can serialize.
final class StatusTask {
  const StatusTask({
    required this.day,
    required this.period,
    required this.kind,
    required this.state,
  });
  final int day;
  final StatusTaskPeriod period;
  final StatusTaskKind kind;
  final StatusTaskState state;

  Map<String, Object?> toJson() => {
    'day': day,
    'period': period.name,
    'kind': switch (kind) {
      StatusTaskKind.cbiS => 'cbi_s',
      StatusTaskKind.pss10Pre => 'pss10_pre',
      StatusTaskKind.postTaskRating => 'post_task_rating',
      StatusTaskKind.vasFPre => 'vas_f_pre',
      StatusTaskKind.vasFPost => 'vas_f_post',
      StatusTaskKind.labSession => 'lab_session',
      _ => kind.name,
    },
    'state': state == StatusTaskState.notYetDue ? 'not_yet_due' : state.name,
  };
}

final class StatusV1 {
  StatusV1({
    required this.participantId,
    required this.deploymentId,
    required this.protocolVersion,
    required this.appVersion,
    required this.revision,
    required this.sourceAt,
    this.healthSourceAt,
    this.healthObservationUnavailable = false,
    required this.phase,
    required this.studyDay,
    required List<StatusTask> tasks,
    required this.collectionState,
    required Map<PermissionKind, PermissionState> permissionHealth,
  }) : tasks = List.unmodifiable(tasks),
       permissionHealth = Map.unmodifiable(permissionHealth);

  final String participantId;
  final String deploymentId;
  final String protocolVersion;
  final String appVersion;
  final int revision;
  final DateTime sourceAt;

  /// Last actual permission/collection observation; absent for legacy reports.
  final DateTime? healthSourceAt;
  final bool healthObservationUnavailable;
  final StudyPhase phase;
  final int? studyDay;
  final List<StatusTask> tasks;
  final CollectionHealthState collectionState;
  final Map<PermissionKind, PermissionState> permissionHealth;

  Map<String, Object?> toJson() => {
    'schema_version': 1,
    'participant_id': participantId,
    'deployment_id': deploymentId,
    'protocol_version': protocolVersion,
    'app_version': appVersion,
    'revision': revision,
    'source_at': sourceAt.toUtc().toIso8601String(),
    if (healthSourceAt != null || healthObservationUnavailable)
      'health_source_at': healthSourceAt?.toUtc().toIso8601String(),
    'phase': switch (phase) {
      StudyPhase.preStudy => 'pre_study',
      StudyPhase.followUp => 'follow_up',
      _ => phase.name,
    },
    'study_day': studyDay,
    'tasks': tasks.map((task) => task.toJson()).toList(),
    'collection_state': switch (collectionState) {
      CollectionHealthState.notStarted => 'not_started',
      CollectionHealthState.attentionNeeded => 'attention_needed',
      _ => collectionState.name,
    },
    'permission_health': {
      for (final kind in PermissionKind.values)
        switch (kind) {
          PermissionKind.physicalActivity => 'physical_activity',
          PermissionKind.usageAccess => 'usage_access',
          PermissionKind.batteryOptimization => 'battery_optimization',
          _ => kind.name,
        }: switch (permissionHealth[kind] ?? PermissionState.unavailable) {
          PermissionState.needsSetup => 'needs_setup',
          PermissionState.allowed => 'allowed',
          PermissionState.unavailable => 'unavailable',
        },
    },
  };
}
