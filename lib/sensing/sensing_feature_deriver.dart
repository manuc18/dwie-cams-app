import 'dart:math' as math;

import '../study/study_models.dart';

final class SensingFeatureBundle {
  const SensingFeatureBundle({
    required this.daily,
    required this.hourly,
    required this.coverage,
  });

  final List<Map<String, Object?>> daily;
  final List<Map<String, Object?>> hourly;
  final List<Map<String, Object?>> coverage;
}

abstract final class SensingFeatureDeriver {
  static const featureVersion = 'sensing-features-v1';
  static const _categories = <String>[
    'game',
    'audio',
    'video',
    'image',
    'social',
    'news',
    'maps',
    'productivity',
    'other',
  ];

  static SensingFeatureBundle derive(Iterable<StudyEvent> source) {
    final events =
        source.where((event) => _sensingTypes.contains(event.type)).toList()
          ..sort(
            (first, second) => first.sourceTime.utcTimestamp.compareTo(
              second.sourceTime.utcTimestamp,
            ),
          );
    final days = <String, _DayBucket>{};
    final hours = <String, _HourBucket>{};
    _DayBucket dayForEvent(StudyEvent event) => days.putIfAbsent(
      _dateKey(event.sourceTime.wallClock),
      () => _DayBucket(
        localDate: _dateKey(event.sourceTime.wallClock),
        studyDay: event.studyDay,
      ),
    );

    for (final event in events) {
      final day = dayForEvent(event);
      switch (event.type) {
        case EventType.battery:
          day.batterySampleCount++;
          break;
        case EventType.connectivity:
          day.connectivitySampleCount++;
          break;
        case EventType.collectionHealth:
          day.heartbeatCount++;
          break;
        default:
          break;
      }
    }

    final screenIntervals = <_Interval>[];
    StudyEvent? openScreen;
    for (final event in events.where(
      (event) => event.type == EventType.screen,
    )) {
      final day = dayForEvent(event);
      day.screenEventCount++;
      final state = event.payload['state'];
      if (state == 'unlocked') {
        day.screenUnlockCount++;
        openScreen ??= event;
      } else if (state == 'on') {
        openScreen ??= event;
      } else if (state == 'off') {
        if (openScreen == null) {
          day.screenUnpairedOffCount++;
          continue;
        }
        final seconds = event.sourceTime.utcTimestamp
            .difference(openScreen.sourceTime.utcTimestamp)
            .inSeconds;
        if (seconds >= 0) {
          final interval = _Interval(
            startUtc: openScreen.sourceTime.utcTimestamp,
            endUtc: event.sourceTime.utcTimestamp,
            offsetMinutes: openScreen.sourceTime.sourceOffsetMinutes,
          );
          screenIntervals.add(interval);
          final startDay = dayForEvent(openScreen);
          startDay.screenSessionDurations.add(seconds);
          _allocateInterval(interval, days, hours, startDay.studyDay, (
            day,
            hour,
            duration,
          ) {
            day.screenOnSeconds += duration;
            hour.screenOnSeconds += duration;
            switch (hour.hour) {
              case < 6:
                day.screenLateNightSeconds += duration;
              case < 12:
                day.screenMorningSeconds += duration;
              case < 18:
                day.screenAfternoonSeconds += duration;
              default:
                day.screenEveningSeconds += duration;
            }
          });
        }
        openScreen = null;
      }
    }
    if (openScreen != null) {
      dayForEvent(openScreen).screenOpenSessionCount++;
    }

    final seenIntervals = <String>{};
    for (final event in events.where(
      (event) => event.type == EventType.appUsage,
    )) {
      final day = dayForEvent(event);
      final key = event.payload['interval_key'];
      final category = event.payload['category'];
      final duration = event.payload['duration_seconds'];
      if (key is! String ||
          category is! String ||
          !_categories.contains(category) ||
          duration is! num ||
          duration <= 0) {
        day.appMalformedIntervalCount++;
        continue;
      }
      if (!seenIntervals.add(key)) {
        day.appDuplicateIntervalCount++;
        continue;
      }
      final seconds = duration.toInt();
      day.appIntervalCount++;
      day.appSeconds[category] = day.appSeconds[category]! + seconds;
      final hour = _hourForEvent(event, hours);
      hour.appSeconds[category] = hour.appSeconds[category]! + seconds;
    }

    final stepEvents = events
        .where((event) => event.type == EventType.steps)
        .where((event) => event.payload['steps_since_reboot'] is num)
        .toList(growable: false);
    for (final event in stepEvents) {
      dayForEvent(event).stepSampleCount++;
    }
    for (var index = 1; index < stepEvents.length; index++) {
      final previous = stepEvents[index - 1];
      final current = stepEvents[index];
      final previousSteps = (previous.payload['steps_since_reboot']! as num)
          .toInt();
      final currentSteps = (current.payload['steps_since_reboot']! as num)
          .toInt();
      final day = dayForEvent(current);
      final reset = currentSteps < previousSteps;
      final delta = math.max(
        0,
        reset ? currentSteps : currentSteps - previousSteps,
      );
      if (reset) day.stepResetCount++;
      final gap = current.sourceTime.utcTimestamp.difference(
        previous.sourceTime.utcTimestamp,
      );
      if (gap > const Duration(hours: 2)) day.stepGapCount++;
      day.stepDelta += delta;
      _hourForEvent(current, hours).stepDelta += delta;

      if (delta > 0 && gap > Duration.zero) {
        final movement = _Interval(
          startUtc: previous.sourceTime.utcTimestamp,
          endUtc: current.sourceTime.utcTimestamp,
          offsetMinutes: previous.sourceTime.sourceOffsetMinutes,
        );
        for (final screen in screenIntervals) {
          final overlap = _overlap(movement, screen);
          if (overlap == null) continue;
          _allocateInterval(overlap, days, hours, previous.studyDay, (
            day,
            hour,
            duration,
          ) {
            day.screenWalkingProxySeconds += duration;
            hour.screenWalkingProxySeconds += duration;
          });
        }
      }
    }

    final orderedDays = days.values.toList()
      ..sort((a, b) => a.localDate.compareTo(b.localDate));
    final orderedHours = hours.values.toList()
      ..sort((a, b) {
        final byDate = a.localDate.compareTo(b.localDate);
        return byDate != 0 ? byDate : a.hour.compareTo(b.hour);
      });
    return SensingFeatureBundle(
      daily: List<Map<String, Object?>>.unmodifiable(
        orderedDays.map(_dailyRow),
      ),
      hourly: List<Map<String, Object?>>.unmodifiable(
        orderedHours.map(_hourlyRow),
      ),
      coverage: List<Map<String, Object?>>.unmodifiable(
        orderedDays.map(_coverageRow),
      ),
    );
  }

  static const _sensingTypes = <EventType>{
    EventType.screen,
    EventType.appUsage,
    EventType.steps,
    EventType.battery,
    EventType.connectivity,
    EventType.collectionHealth,
  };

  static Map<String, Object?> _dailyRow(_DayBucket day) {
    final sessions = [...day.screenSessionDurations]..sort();
    final totalApp = day.appSeconds.values.fold<int>(0, (a, b) => a + b);
    final mean = sessions.isEmpty
        ? null
        : sessions.reduce((a, b) => a + b) / sessions.length;
    final median = sessions.isEmpty
        ? null
        : sessions.length.isOdd
        ? sessions[sessions.length ~/ 2].toDouble()
        : (sessions[sessions.length ~/ 2 - 1] +
                  sessions[sessions.length ~/ 2]) /
              2;
    return <String, Object?>{
      'feature_version': featureVersion,
      'study_day': day.studyDay,
      'local_date': day.localDate,
      'screen_on_seconds': day.screenOnSeconds,
      'screen_unlock_count': day.screenUnlockCount,
      'screen_session_count': sessions.length,
      'screen_session_mean_seconds': mean == null
          ? null
          : double.parse(mean.toStringAsFixed(3)),
      'screen_session_median_seconds': median,
      'screen_session_max_seconds': sessions.isEmpty ? null : sessions.last,
      'screen_short_session_count': sessions
          .where((value) => value <= 15)
          .length,
      'screen_morning_seconds': day.screenMorningSeconds,
      'screen_afternoon_seconds': day.screenAfternoonSeconds,
      'screen_evening_seconds': day.screenEveningSeconds,
      'screen_late_night_seconds': day.screenLateNightSeconds,
      'app_usage_total_seconds': totalApp,
      for (final category in _categories) ...<String, Object?>{
        'app_${category}_seconds': day.appSeconds[category],
        'app_${category}_proportion': totalApp == 0
            ? null
            : day.appSeconds[category]! / totalApp,
      },
      'app_session_count': null,
      'app_switch_count': null,
      'step_delta': day.stepDelta,
      'step_reset_count': day.stepResetCount,
      'screen_walking_proxy_seconds': day.screenWalkingProxySeconds,
    };
  }

  static Map<String, Object?> _hourlyRow(_HourBucket hour) => <String, Object?>{
    'feature_version': featureVersion,
    'study_day': hour.studyDay,
    'local_date': hour.localDate,
    'local_hour': hour.hour,
    'screen_on_seconds': hour.screenOnSeconds,
    'step_delta': hour.stepDelta,
    'screen_walking_proxy_seconds': hour.screenWalkingProxySeconds,
    'app_usage_total_seconds': hour.appSeconds.values.fold<int>(
      0,
      (a, b) => a + b,
    ),
    for (final category in _categories)
      'app_${category}_seconds': hour.appSeconds[category],
  };

  static Map<String, Object?> _coverageRow(_DayBucket day) {
    final appTotal = day.appSeconds.values.fold<int>(0, (a, b) => a + b);
    final other = day.appSeconds['other']!;
    return <String, Object?>{
      'feature_version': featureVersion,
      'study_day': day.studyDay,
      'local_date': day.localDate,
      'screen_event_count': day.screenEventCount,
      'screen_unpaired_off_count': day.screenUnpairedOffCount,
      'screen_open_session_count': day.screenOpenSessionCount,
      'screen_coverage_state': day.screenEventCount == 0
          ? 'missing'
          : day.screenUnpairedOffCount > 0 || day.screenOpenSessionCount > 0
          ? 'partial'
          : 'complete',
      'app_interval_count': day.appIntervalCount,
      'app_duplicate_interval_count': day.appDuplicateIntervalCount,
      'app_malformed_interval_count': day.appMalformedIntervalCount,
      'app_classified_seconds': appTotal - other,
      'app_other_seconds': other,
      'app_classification_coverage': appTotal == 0
          ? null
          : (appTotal - other) / appTotal,
      'app_switching_supported': false,
      'app_coverage_state': day.appIntervalCount == 0 ? 'missing' : 'observed',
      'step_sample_count': day.stepSampleCount,
      'step_reset_count': day.stepResetCount,
      'step_gap_count': day.stepGapCount,
      'step_coverage_state': day.stepSampleCount == 0
          ? 'missing'
          : day.stepGapCount > 0
          ? 'partial'
          : 'observed',
      'battery_sample_count': day.batterySampleCount,
      'connectivity_sample_count': day.connectivitySampleCount,
      'collection_heartbeat_count': day.heartbeatCount,
    };
  }

  static _HourBucket _hourForEvent(
    StudyEvent event,
    Map<String, _HourBucket> hours,
  ) {
    final wall = event.sourceTime.wallClock;
    final date = _dateKey(wall);
    return hours.putIfAbsent(
      '$date:${wall.hour}',
      () => _HourBucket(
        localDate: date,
        studyDay: event.studyDay,
        hour: wall.hour,
      ),
    );
  }

  static void _allocateInterval(
    _Interval interval,
    Map<String, _DayBucket> days,
    Map<String, _HourBucket> hours,
    int startStudyDay,
    void Function(_DayBucket day, _HourBucket hour, int seconds) add,
  ) {
    var cursor = interval.startUtc;
    final startLocal = cursor.add(Duration(minutes: interval.offsetMinutes));
    final startDate = DateTime.utc(
      startLocal.year,
      startLocal.month,
      startLocal.day,
    );
    while (cursor.isBefore(interval.endUtc)) {
      final local = cursor.add(Duration(minutes: interval.offsetMinutes));
      final nextLocalHour = DateTime.utc(
        local.year,
        local.month,
        local.day,
        local.hour + 1,
      );
      final nextUtc = nextLocalHour.subtract(
        Duration(minutes: interval.offsetMinutes),
      );
      final end = nextUtc.isBefore(interval.endUtc) ? nextUtc : interval.endUtc;
      final seconds = end.difference(cursor).inSeconds;
      if (seconds <= 0) break;
      final date = _dateKey(local);
      final localDate = DateTime.utc(local.year, local.month, local.day);
      final studyDay = startStudyDay + localDate.difference(startDate).inDays;
      final day = days.putIfAbsent(
        date,
        () => _DayBucket(localDate: date, studyDay: studyDay),
      );
      final hour = hours.putIfAbsent(
        '$date:${local.hour}',
        () =>
            _HourBucket(localDate: date, studyDay: studyDay, hour: local.hour),
      );
      add(day, hour, seconds);
      cursor = end;
    }
  }

  static _Interval? _overlap(_Interval first, _Interval second) {
    final start = first.startUtc.isAfter(second.startUtc)
        ? first.startUtc
        : second.startUtc;
    final end = first.endUtc.isBefore(second.endUtc)
        ? first.endUtc
        : second.endUtc;
    return end.isAfter(start)
        ? _Interval(
            startUtc: start,
            endUtc: end,
            offsetMinutes: second.offsetMinutes,
          )
        : null;
  }

  static String _dateKey(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}

final class _Interval {
  const _Interval({
    required this.startUtc,
    required this.endUtc,
    required this.offsetMinutes,
  });

  final DateTime startUtc;
  final DateTime endUtc;
  final int offsetMinutes;
}

final class _DayBucket {
  _DayBucket({required this.localDate, required this.studyDay});

  final String localDate;
  final int studyDay;
  int screenEventCount = 0;
  int screenUnlockCount = 0;
  int screenUnpairedOffCount = 0;
  int screenOpenSessionCount = 0;
  int screenOnSeconds = 0;
  int screenMorningSeconds = 0;
  int screenAfternoonSeconds = 0;
  int screenEveningSeconds = 0;
  int screenLateNightSeconds = 0;
  final List<int> screenSessionDurations = <int>[];
  final Map<String, int> appSeconds = <String, int>{
    for (final category in SensingFeatureDeriver._categories) category: 0,
  };
  int appIntervalCount = 0;
  int appDuplicateIntervalCount = 0;
  int appMalformedIntervalCount = 0;
  int stepSampleCount = 0;
  int stepDelta = 0;
  int stepResetCount = 0;
  int stepGapCount = 0;
  int screenWalkingProxySeconds = 0;
  int batterySampleCount = 0;
  int connectivitySampleCount = 0;
  int heartbeatCount = 0;
}

final class _HourBucket {
  _HourBucket({
    required this.localDate,
    required this.studyDay,
    required this.hour,
  });

  final String localDate;
  final int studyDay;
  final int hour;
  int screenOnSeconds = 0;
  int stepDelta = 0;
  int screenWalkingProxySeconds = 0;
  final Map<String, int> appSeconds = <String, int>{
    for (final category in SensingFeatureDeriver._categories) category: 0,
  };
}
