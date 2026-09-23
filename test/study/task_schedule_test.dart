import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/study/task_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const regular = <TaskKind>[TaskKind.ema, TaskKind.pvt];
  final expected = <int, Map<EmaPeriod, List<TaskKind>>>{
    1: <EmaPeriod, List<TaskKind>>{
      EmaPeriod.morning: regular,
      EmaPeriod.evening: <TaskKind>[...regular, TaskKind.cbiS],
    },
    2: <EmaPeriod, List<TaskKind>>{
      EmaPeriod.morning: regular,
      EmaPeriod.evening: <TaskKind>[
        TaskKind.ema,
        TaskKind.flanker,
        TaskKind.pvt,
      ],
    },
    3: <EmaPeriod, List<TaskKind>>{
      EmaPeriod.morning: regular,
      EmaPeriod.evening: regular,
    },
    4: <EmaPeriod, List<TaskKind>>{
      EmaPeriod.morning: regular,
      EmaPeriod.evening: <TaskKind>[...regular, TaskKind.cbiS],
    },
    5: <EmaPeriod, List<TaskKind>>{
      EmaPeriod.morning: regular,
      EmaPeriod.evening: <TaskKind>[
        TaskKind.ema,
        TaskKind.flanker,
        TaskKind.pvt,
      ],
    },
    6: <EmaPeriod, List<TaskKind>>{
      EmaPeriod.morning: regular,
      EmaPeriod.evening: regular,
    },
    7: <EmaPeriod, List<TaskKind>>{
      EmaPeriod.morning: regular,
      EmaPeriod.evening: regular,
    },
    8: <EmaPeriod, List<TaskKind>>{
      EmaPeriod.morning: <TaskKind>[],
      EmaPeriod.evening: <TaskKind>[TaskKind.cbiS],
    },
    9: <EmaPeriod, List<TaskKind>>{
      EmaPeriod.morning: regular,
      EmaPeriod.evening: <TaskKind>[
        TaskKind.ema,
        TaskKind.flanker,
        TaskKind.pvt,
      ],
    },
    10: <EmaPeriod, List<TaskKind>>{
      EmaPeriod.morning: regular,
      EmaPeriod.evening: regular,
    },
    11: <EmaPeriod, List<TaskKind>>{
      EmaPeriod.morning: regular,
      EmaPeriod.evening: <TaskKind>[...regular, TaskKind.cbiS],
    },
    12: <EmaPeriod, List<TaskKind>>{
      EmaPeriod.morning: regular,
      EmaPeriod.evening: <TaskKind>[
        TaskKind.ema,
        TaskKind.flanker,
        TaskKind.pvt,
      ],
    },
    13: <EmaPeriod, List<TaskKind>>{
      EmaPeriod.morning: regular,
      EmaPeriod.evening: regular,
    },
    14: <EmaPeriod, List<TaskKind>>{
      EmaPeriod.morning: regular,
      EmaPeriod.evening: regular,
    },
    15: <EmaPeriod, List<TaskKind>>{
      EmaPeriod.morning: regular,
      EmaPeriod.evening: regular,
    },
  };

  test('matches the approved task matrix exactly', () {
    const schedule = StudyTaskSchedule();
    for (final day in expected.keys) {
      for (final period in EmaPeriod.values) {
        final plan = schedule.planForOrdinal(day, period);
        expect(plan.tasks, expected[day]![period], reason: plan.id);
        expect(plan.relativeDay, day - 8);
      }
    }
  });

  test('days outside one through fifteen contain no tasks', () {
    const schedule = StudyTaskSchedule();
    for (final day in <int>[-1, 0, 16, 20]) {
      for (final period in EmaPeriod.values) {
        expect(schedule.planForOrdinal(day, period).tasks, isEmpty);
      }
    }
  });
}
