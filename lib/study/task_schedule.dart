import 'study_models.dart';

enum TaskKind { ema, pvt, flanker, cbiS }

enum BatteryTaskState { pending, interrupted, completed }

final class BatteryTask {
  const BatteryTask({required this.kind, required this.state});

  final TaskKind kind;
  final BatteryTaskState state;
}

final class BatteryPlan {
  BatteryPlan({
    required this.ordinalDay,
    required this.relativeDay,
    required this.period,
    required List<TaskKind> tasks,
  }) : tasks = List<TaskKind>.unmodifiable(tasks);

  final int ordinalDay;
  final int relativeDay;
  final EmaPeriod period;
  final List<TaskKind> tasks;

  String get id => 'day-$ordinalDay-${period.name}';
}

final class StudyTaskSchedule {
  const StudyTaskSchedule();

  static const Set<int> _flankerDays = <int>{2, 5, 9, 12};
  static const Set<int> _cbiDays = <int>{1, 4, 8, 11};

  BatteryPlan planForOrdinal(int ordinalDay, EmaPeriod period) {
    final tasks = <TaskKind>[];
    if (ordinalDay >= 1 && ordinalDay <= 15) {
      if (ordinalDay == 8) {
        if (period == EmaPeriod.evening) tasks.add(TaskKind.cbiS);
      } else {
        tasks.add(TaskKind.ema);
        if (period == EmaPeriod.evening && _flankerDays.contains(ordinalDay)) {
          tasks.add(TaskKind.flanker);
        }
        tasks.add(TaskKind.pvt);
        if (period == EmaPeriod.evening && _cbiDays.contains(ordinalDay)) {
          tasks.add(TaskKind.cbiS);
        }
      }
    }
    return BatteryPlan(
      ordinalDay: ordinalDay,
      relativeDay: ordinalDay - 8,
      period: period,
      tasks: tasks,
    );
  }
}

final class BatteryProgress {
  BatteryProgress._(this.plan, this.tasks);

  factory BatteryProgress.fromEvents(
    BatteryPlan plan,
    Iterable<StudyEvent> events,
  ) {
    final relevant = events.where((event) => _belongsTo(event, plan)).toList();
    final completed = <TaskKind>{};
    final interrupted = <TaskKind>{};
    for (final event in relevant) {
      final kind = _kindFor(event);
      if (kind == null) continue;
      if (_isCompletion(event.type)) completed.add(kind);
      if (event.type == EventType.taskStarted ||
          event.type == EventType.taskAborted) {
        interrupted.add(kind);
      }
    }
    interrupted.removeAll(completed);
    return BatteryProgress._(
      plan,
      List<BatteryTask>.unmodifiable(
        plan.tasks.map(
          (kind) => BatteryTask(
            kind: kind,
            state: completed.contains(kind)
                ? BatteryTaskState.completed
                : interrupted.contains(kind)
                ? BatteryTaskState.interrupted
                : BatteryTaskState.pending,
          ),
        ),
      ),
    );
  }

  final BatteryPlan plan;
  final List<BatteryTask> tasks;

  TaskKind? get nextTask {
    for (final task in tasks) {
      if (task.state != BatteryTaskState.completed) return task.kind;
    }
    return null;
  }

  bool get isComplete => nextTask == null;

  bool canStart(TaskKind kind) => nextTask == kind;

  static bool _belongsTo(StudyEvent event, BatteryPlan plan) {
    if (event.studyDay != plan.relativeDay) return false;
    return event.payload['period'] == plan.period.name ||
        event.payload['plan_id'] == plan.id;
  }

  static TaskKind? _kindFor(StudyEvent event) {
    final raw = event.payload['task_kind'];
    if (raw is String) {
      return TaskKind.values.where((kind) => kind.name == raw).firstOrNull;
    }
    return switch (event.type) {
      EventType.emaSubmitted => TaskKind.ema,
      EventType.pvtCompleted => TaskKind.pvt,
      EventType.flankerCompleted => TaskKind.flanker,
      EventType.cbiSSubmitted => TaskKind.cbiS,
      _ => null,
    };
  }

  static bool _isCompletion(EventType type) => switch (type) {
    EventType.emaSubmitted ||
    EventType.pvtCompleted ||
    EventType.flankerCompleted ||
    EventType.cbiSSubmitted => true,
    _ => false,
  };
}
