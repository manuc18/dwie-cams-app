import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../study/study_engine.dart';
import '../study/study_models.dart';
import '../study/study_schedule.dart';
import '../study/task_schedule.dart';

final class ScheduledStudyNotification {
  const ScheduledStudyNotification({
    required this.id,
    required this.when,
    required this.sourceOffsetMinutes,
    required this.period,
    required this.title,
    required this.body,
    required this.payload,
  });

  final int id;
  final DateTime when;
  final int sourceOffsetMinutes;
  final EmaPeriod period;
  final String title;
  final String body;
  final String payload;
}

abstract interface class StudyNotificationBackend {
  Future<void> initialize();
  Future<void> schedule(ScheduledStudyNotification notification);
  Future<void> cancel(int id);
}

final class EmaNotificationService {
  EmaNotificationService({required StudyNotificationBackend backend})
    : _backend = backend;

  final StudyNotificationBackend _backend;
  var _initialized = false;

  Future<void> synchronize({
    required StudySchedule schedule,
    required StudySnapshot snapshot,
    required SourceTimestamp now,
    Set<String> completedBatteryIds = const <String>{},
  }) async {
    if (!_initialized) {
      await _backend.initialize();
      _initialized = true;
    }
    await _cancelAll(schedule);
    if (snapshot.isComplete ||
        now.localCalendarDate.isAfter(schedule.endDate)) {
      return;
    }
    final firstDay = now.localCalendarDate.isBefore(schedule.startDate)
        ? schedule.startDate
        : now.localCalendarDate;
    for (
      var day = firstDay;
      !day.isAfter(schedule.endDate);
      day = day.add(const Duration(days: 1))
    ) {
      for (final period in EmaPeriod.values) {
        final plan = const StudyTaskSchedule().planForOrdinal(
          schedule.ordinalDayAt(day),
          period,
        );
        if (plan.tasks.isEmpty || completedBatteryIds.contains(plan.id)) {
          continue;
        }
        for (final reminder in _reminders(day, period)) {
          if (!reminder.isAfter(now.wallClock)) continue;
          await _backend.schedule(
            ScheduledStudyNotification(
              id: _id(day, period, reminder.minute == 15 ? 1 : 0),
              when: reminder,
              sourceOffsetMinutes: now.sourceOffsetMinutes,
              period: period,
              title: '${_periodName(period)} tasks',
              body: '${plan.tasks.map(_taskName).join(', ')} are ready.',
              payload: 'battery:${plan.id}',
            ),
          );
        }
      }
    }
  }

  Future<void> _cancelAll(StudySchedule schedule) async {
    for (
      var day = schedule.startDate;
      !day.isAfter(schedule.endDate);
      day = day.add(const Duration(days: 1))
    ) {
      for (final period in EmaPeriod.values) {
        await _backend.cancel(_id(day, period, 0));
        await _backend.cancel(_id(day, period, 1));
      }
    }
  }

  static List<DateTime> _reminders(DateTime day, EmaPeriod period) =>
      period == EmaPeriod.morning
      ? <DateTime>[
          DateTime(day.year, day.month, day.day, 7),
          DateTime(day.year, day.month, day.day, 10, 15),
        ]
      : <DateTime>[
          DateTime(day.year, day.month, day.day, 18),
          DateTime(day.year, day.month, day.day, 21, 15),
        ];

  static int _id(DateTime day, EmaPeriod period, int slot) =>
      (day.year * 10000 + day.month * 100 + day.day) * 10 +
      period.index * 2 +
      slot;

  static String _periodName(EmaPeriod period) =>
      period == EmaPeriod.morning ? 'Morning' : 'Evening';

  static String _taskName(TaskKind task) => switch (task) {
    TaskKind.ema => 'EMA',
    TaskKind.pvt => 'PVT',
    TaskKind.flanker => 'Flanker',
    TaskKind.cbiS => 'CBI-S',
  };
}

final class FlutterStudyNotificationBackend
    implements StudyNotificationBackend {
  FlutterStudyNotificationBackend({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  @override
  Future<void> initialize() async {
    tz_data.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
  }

  @override
  Future<void> cancel(int id) => _plugin.cancel(id: id);

  @override
  Future<void> schedule(ScheduledStudyNotification notification) async {
    final utcInstant = DateTime.utc(
      notification.when.year,
      notification.when.month,
      notification.when.day,
      notification.when.hour,
      notification.when.minute,
    ).subtract(Duration(minutes: notification.sourceOffsetMinutes));
    await _plugin.zonedSchedule(
      id: notification.id,
      title: notification.title,
      body: notification.body,
      payload: notification.payload,
      scheduledDate: tz.TZDateTime.from(utcInstant, tz.UTC),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'dwie_ema',
          'DWIE check-ins',
          channelDescription:
              'Reminders for morning and evening DWIE study check-ins.',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }
}

final class FakeNotificationBackend implements StudyNotificationBackend {
  final Map<int, ScheduledStudyNotification> _scheduled =
      <int, ScheduledStudyNotification>{};

  List<ScheduledStudyNotification> get scheduled =>
      List<ScheduledStudyNotification>.unmodifiable(_scheduled.values);

  @override
  Future<void> initialize() async {}

  @override
  Future<void> cancel(int id) async {
    _scheduled.remove(id);
  }

  @override
  Future<void> schedule(ScheduledStudyNotification notification) async {
    _scheduled[notification.id] = notification;
  }
}
