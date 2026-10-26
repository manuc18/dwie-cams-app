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
  static const featureVersion = 'sensing-features-v2';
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
          ..sort((first, second) {
            final time = first.sourceTime.utcTimestamp.compareTo(
              second.sourceTime.utcTimestamp,
            );
            if (time != 0) return time;
            if (first.payload['monitor_run_id'] != null &&
                first.payload['monitor_run_id'] ==
                    second.payload['monitor_run_id']) {
              final a = first.payload['native_sequence'];
              final b = second.payload['native_sequence'];
              if (a is int && b is int) return a.compareTo(b);
            }
            return first.id.compareTo(second.id);
          });
    final days = <String, _DayBucket>{};
    final hours = <String, _HourBucket>{};
    _DayBucket dayForEvent(StudyEvent event) {
      var wall = event.sourceTime.wallClock;
      var studyDay = event.studyDay;
      // Precise usage/checkpoint bounds are half-open. Attribute their metadata
      // to the last included instant, including at the study's midnight end.
      if (event.payload['usage_provenance'] == 'android_usage_events_v2' &&
          (event.type == EventType.appUsage ||
              (event.type == EventType.collectionHealth &&
                  event.payload['status'] == 'app_usage_checkpoint'))) {
        final startValue = event.payload['interval_start'];
        final endValue = event.payload['interval_end'];
        final start = startValue is String
            ? DateTime.tryParse(startValue)
            : null;
        final end = endValue is String ? DateTime.tryParse(endValue) : null;
        if (start != null &&
            end != null &&
            end.isAfter(start) &&
            !end.isAfter(event.sourceTime.utcTimestamp)) {
          final includedWall = end
              .toUtc()
              .subtract(const Duration(microseconds: 1))
              .add(Duration(minutes: event.sourceTime.sourceOffsetMinutes));
          studyDay += DateTime.utc(
            includedWall.year,
            includedWall.month,
            includedWall.day,
          ).difference(DateTime.utc(wall.year, wall.month, wall.day)).inDays;
          wall = includedWall;
        }
      }
      return days.putIfAbsent(
        _dateKey(wall),
        () => _DayBucket(localDate: _dateKey(wall), studyDay: studyDay),
      );
    }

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
          if (event.payload['status'] == 'heartbeat') day.heartbeatCount++;
          break;
        default:
          break;
      }
    }

    // A paired transition is only an observation, not full-day coverage.
    // Heartbeats arrive every 15 minutes; allow one missed heartbeat.
    final heartbeats = events
        .where(
          (e) =>
              e.type == EventType.collectionHealth &&
              e.payload['status'] == 'heartbeat',
        )
        .map((e) => e.sourceTime.utcTimestamp)
        .toList();
    bool screenContinuouslyObserved(DateTime start, DateTime end) {
      var cursor = start;
      for (final heartbeat in heartbeats) {
        if (!heartbeat.isAfter(start) || !heartbeat.isBefore(end)) continue;
        if (heartbeat.difference(cursor) > const Duration(minutes: 30)) {
          return false;
        }
        cursor = heartbeat;
      }
      return end.difference(cursor) <= const Duration(minutes: 30);
    }

    // Native snapshots bound observed time without inventing unlocks or new
    // sessions. Never bridge an engine/listener restart or an unobserved gap.
    StudyEvent? previousNative, nativeSessionStart;
    for (final current in events.where(
      (event) =>
          event.type == EventType.screen &&
          event.payload['sensing_provenance'] == 'android_sensing_monitor_v1',
    )) {
      final day = dayForEvent(current);
      final snapshot = current.payload['sample_kind'] == 'state_snapshot';
      final state = current.payload['state'];
      if (snapshot) {
        day.screenSnapshotCount++;
      } else {
        day.screenEventCount++;
        if (state == 'unlocked') day.screenUnlockCount++;
      }
      final previous = previousNative;
      final gap = previous == null
          ? Duration.zero
          : current.sourceTime.utcTimestamp.difference(
              previous.sourceTime.utcTimestamp,
            );
      final continuous =
          previous != null &&
          previous.payload['monitor_run_id'] ==
              current.payload['monitor_run_id'] &&
          current.payload['continuity_gap'] != true &&
          gap >= Duration.zero &&
          gap <= const Duration(minutes: 10);
      if (continuous) {
        final on = previous.payload['state'] != 'off';
        _allocateInterval(
          _Interval(
            startUtc: previous.sourceTime.utcTimestamp,
            endUtc: current.sourceTime.utcTimestamp,
            offsetMinutes: previous.sourceTime.sourceOffsetMinutes,
          ),
          days,
          hours,
          previous.studyDay,
          (bucket, hour, duration) {
            bucket.screenObserved = hour.screenObserved = true;
            bucket.screenObservedSeconds += duration;
            if (!on) return;
            bucket.screenOnSeconds += duration;
            hour.screenOnSeconds += duration;
            switch (hour.hour) {
              case < 6:
                bucket.screenLateNightSeconds += duration;
              case < 12:
                bucket.screenMorningSeconds += duration;
              case < 18:
                bucket.screenAfternoonSeconds += duration;
              default:
                bucket.screenEveningSeconds += duration;
            }
          },
        );
      } else if (previous != null) {
        day.screenGapCount++;
        nativeSessionStart = null;
      } else if (state != 'off') {
        day.screenLeftCensoredCount++;
      }
      if (!snapshot && state == 'on') nativeSessionStart ??= current;
      if (!snapshot && state == 'off') {
        final session = nativeSessionStart;
        if (session != null && continuous) {
          dayForEvent(session).screenSessionDurations.add(
            current.sourceTime.utcTimestamp
                .difference(session.sourceTime.utcTimestamp)
                .inSeconds,
          );
        } else {
          day.screenUnpairedOffCount++;
        }
        nativeSessionStart = null;
      }
      previousNative = current;
    }
    if (nativeSessionStart != null) {
      dayForEvent(nativeSessionStart).screenOpenSessionCount++;
    }

    StudyEvent? openScreen;
    for (final event in events.where(
      (event) =>
          event.type == EventType.screen &&
          event.payload['sensing_provenance'] != 'android_sensing_monitor_v1',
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
        if (!screenContinuouslyObserved(
          openScreen.sourceTime.utcTimestamp,
          event.sourceTime.utcTimestamp,
        )) {
          day.screenGapCount++;
          final startDay = dayForEvent(openScreen);
          if (!identical(startDay, day)) startDay.screenGapCount++;
        } else if (seconds >= 0) {
          final interval = _Interval(
            startUtc: openScreen.sourceTime.utcTimestamp,
            endUtc: event.sourceTime.utcTimestamp,
            offsetMinutes: openScreen.sourceTime.sourceOffsetMinutes,
          );
          final startDay = dayForEvent(openScreen);
          startDay.screenSessionDurations.add(seconds);
          startDay.screenObserved = true;
          if (seconds == 0) {
            _hourForEvent(openScreen, hours).screenObserved = true;
          }
          _allocateInterval(interval, days, hours, startDay.studyDay, (
            day,
            hour,
            duration,
          ) {
            day.screenObserved = hour.screenObserved = true;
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

    final seenIntervals = <String, _UsageInterval>{};
    final usage = <_UsageInterval>[];
    DateTime? parseBound(Object? value) {
      if (value is! String ||
          !RegExp(r'(Z|[+-]\d{2}:\d{2})$').hasMatch(value)) {
        return null;
      }
      return DateTime.tryParse(value)?.toUtc();
    }

    for (final event in events.where(
      (e) =>
          e.type == EventType.collectionHealth &&
          e.payload['status'] == 'app_usage_checkpoint' &&
          e.payload['usage_provenance'] == 'android_usage_events_v2',
    )) {
      final start = parseBound(event.payload['interval_start']);
      final end = parseBound(event.payload['interval_end']);
      final measurementDay = dayForEvent(event);
      if (start == null ||
          end == null ||
          !end.isAfter(start) ||
          end.isAfter(event.sourceTime.utcTimestamp)) {
        measurementDay.appMalformedIntervalCount++;
        continue;
      }
      final startWall = start.add(
        Duration(minutes: event.sourceTime.sourceOffsetMinutes),
      );
      final wall = event.sourceTime.wallClock;
      final dayDifference = DateTime.utc(
        startWall.year,
        startWall.month,
        startWall.day,
      ).difference(DateTime.utc(wall.year, wall.month, wall.day)).inDays;
      _allocateInterval(
        _Interval(
          startUtc: start,
          endUtc: end,
          offsetMinutes: event.sourceTime.sourceOffsetMinutes,
        ),
        days,
        hours,
        event.studyDay + dayDifference,
        (day, hour, seconds) {
          if (event.payload['coverage_state'] == 'observed') {
            day.appObservedCoverage = hour.appObservedCoverage = true;
          } else {
            day.appPartialCoverage = hour.appPartialCoverage = true;
          }
        },
      );
    }
    for (final event in events.where((e) => e.type == EventType.appUsage)) {
      final day = dayForEvent(event);
      final key = event.payload['interval_key'];
      final category = event.payload['category'];
      final duration = event.payload['duration_seconds'];
      final start = parseBound(event.payload['interval_start']);
      final end = parseBound(event.payload['interval_end']);
      if (key is! String ||
          key.isEmpty ||
          category is! String ||
          !_categories.contains(category) ||
          duration is! num ||
          !duration.isFinite ||
          duration <= 0) {
        day.appMalformedIntervalCount++;
        continue;
      }
      if (event.payload['usage_provenance'] != 'android_usage_events_v2') {
        day.appUnverifiableIntervalCount++;
        continue;
      }
      if (start == null ||
          end == null ||
          !end.isAfter(start) ||
          (duration != end.difference(start).inMilliseconds / 1000 &&
              duration != end.difference(start).inSeconds) ||
          end.isAfter(event.sourceTime.utcTimestamp)) {
        day.appMalformedIntervalCount++;
        continue;
      }
      final interval = _UsageInterval(
        event,
        category,
        _Interval(
          startUtc: start,
          endUtc: end,
          offsetMinutes: event.sourceTime.sourceOffsetMinutes,
        ),
      );
      final previous = seenIntervals[key];
      if (previous != null) {
        if (previous.category == category &&
            previous.interval.startUtc == start &&
            previous.interval.endUtc == end) {
          day.appDuplicateIntervalCount++;
        } else {
          previous.conflicting = true;
          interval.conflicting = true;
          usage.add(interval);
        }
        continue;
      }
      seenIntervals[key] = interval;
      usage.add(interval);
    }
    // Any intersecting foreground segments are ambiguous. Exclude both rather
    // than choosing a category or silently clipping participant observations.
    usage.sort((a, b) => a.interval.startUtc.compareTo(b.interval.startUtc));
    for (var i = 0; i < usage.length; i++) {
      for (
        var j = i + 1;
        j < usage.length &&
            usage[j].interval.startUtc.isBefore(usage[i].interval.endUtc);
        j++
      ) {
        usage[i].conflicting = usage[j].conflicting = true;
      }
    }
    for (final item in usage) {
      final day = dayForEvent(item.event);
      if (item.conflicting) {
        day.appOverlappingIntervalCount++;
        continue;
      }
      final startWall = item.interval.startUtc.add(
        Duration(minutes: item.interval.offsetMinutes),
      );
      final measurementWall = item.event.sourceTime.wallClock;
      final dayDifference =
          DateTime.utc(startWall.year, startWall.month, startWall.day)
              .difference(
                DateTime.utc(
                  measurementWall.year,
                  measurementWall.month,
                  measurementWall.day,
                ),
              )
              .inDays;
      final touchedDays = <_DayBucket>{};
      _allocateInterval(
        item.interval,
        days,
        hours,
        item.event.studyDay + dayDifference,
        (day, hour, milliseconds) {
          touchedDays.add(day);
          hour.appObservedCoverage = true;
          hour.appIntervalCount++;
          day.appMilliseconds[item.category] =
              day.appMilliseconds[item.category]! + milliseconds;
          hour.appMilliseconds[item.category] =
              hour.appMilliseconds[item.category]! + milliseconds;
        },
        preciseMilliseconds: true,
      );
      for (final touched in touchedDays) {
        touched.appIntervalCount++;
      }
    }

    // A rejected segment prevents a zero claim even if a poll was successful.
    for (final hour in hours.values) {
      final day = days[hour.localDate];
      if (day != null && day.appRejectedIntervalCount > 0) {
        hour.appPartialCoverage = true;
      }
    }

    final stepEvents = events
        .where((event) => event.type == EventType.steps)
        .where((event) {
          final steps = event.payload['steps_since_reboot'];
          return steps is num &&
              steps.isFinite &&
              steps >= 0 &&
              steps == steps.toInt();
        })
        .toList(growable: false);
    for (final event in stepEvents) {
      final bucket = dayForEvent(event);
      bucket.stepSampleCount++;
      final age = event.payload['counter_event_age_ms'];
      if (age is num && age > const Duration(minutes: 10).inMilliseconds) {
        bucket.stepStaleSnapshotCount++;
      }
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
      final delta = currentSteps - previousSteps;
      if (reset) {
        day.stepResetCount++;
        continue; // The reboot time and steps before the first sample are unknown.
      }
      final gap = current.sourceTime.utcTimestamp.difference(
        previous.sourceTime.utcTimestamp,
      );
      final currentNative =
          current.payload['sensing_provenance'] == 'android_sensing_monitor_v1';
      final previousNative =
          previous.payload['sensing_provenance'] ==
          'android_sensing_monitor_v1';
      final nativeBoundary =
          (currentNative || previousNative) &&
          (current.payload['monitor_run_id'] !=
                  previous.payload['monitor_run_id'] ||
              current.payload['step_listener_epoch'] !=
                  previous.payload['step_listener_epoch']);
      if (!nativeBoundary && gap == Duration.zero && delta == 0) continue;
      if (gap >
              (currentNative
                  ? const Duration(minutes: 10)
                  : const Duration(hours: 2)) ||
          gap <= Duration.zero ||
          nativeBoundary) {
        day.stepGapCount++;
        day.stepUnallocatedDelta += delta;
        continue;
      }
      final previousWall = previous.sourceTime.wallClock;
      final currentWall = current.sourceTime.wallClock;
      if (_dateKey(previousWall) != _dateKey(currentWall) ||
          previous.sourceTime.sourceOffsetMinutes !=
              current.sourceTime.sourceOffsetMinutes) {
        day.stepUnallocatedDelta += delta;
        continue;
      }
      day.stepObserved = true;
      day.stepDelta += delta;
      if (previousWall.hour == currentWall.hour) {
        final hour = _hourForEvent(current, hours);
        hour.stepObserved = true;
        hour.stepDelta += delta;
      } else {
        day.stepHourlyUnallocatedDelta += delta;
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
    final totalApp = day.appMilliseconds.values.fold<int>(0, (a, b) => a + b);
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
      'screen_on_seconds': day.screenObserved ? day.screenOnSeconds : null,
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
      'screen_morning_seconds': day.screenObserved
          ? day.screenMorningSeconds
          : null,
      'screen_afternoon_seconds': day.screenObserved
          ? day.screenAfternoonSeconds
          : null,
      'screen_evening_seconds': day.screenObserved
          ? day.screenEveningSeconds
          : null,
      'screen_late_night_seconds': day.screenObserved
          ? day.screenLateNightSeconds
          : null,
      'app_usage_total_seconds': !day.appHasValue ? null : totalApp / 1000,
      for (final category in _categories) ...<String, Object?>{
        'app_${category}_seconds': !day.appHasValue
            ? null
            : day.appMilliseconds[category]! / 1000,
        'app_${category}_proportion': totalApp == 0
            ? null
            : day.appMilliseconds[category]! / totalApp,
      },
      'app_session_count': null,
      'app_switch_count': null,
      'step_delta': day.stepObserved ? day.stepDelta : null,
      'step_reset_count': day.stepResetCount,
      'screen_walking_proxy_seconds': null,
    };
  }

  static Map<String, Object?> _hourlyRow(_HourBucket hour) => <String, Object?>{
    'feature_version': featureVersion,
    'study_day': hour.studyDay,
    'local_date': hour.localDate,
    'local_hour': hour.hour,
    'screen_on_seconds': hour.screenObserved ? hour.screenOnSeconds : null,
    'step_delta': hour.stepObserved ? hour.stepDelta : null,
    'screen_walking_proxy_seconds': null,
    'app_usage_total_seconds': !hour.appHasValue
        ? null
        : hour.appMilliseconds.values.fold<int>(0, (a, b) => a + b) / 1000,
    for (final category in _categories)
      'app_${category}_seconds': hour.appHasValue
          ? hour.appMilliseconds[category]! / 1000
          : null,
  };

  static Map<String, Object?> _coverageRow(_DayBucket day) {
    final appTotal = day.appMilliseconds.values.fold<int>(0, (a, b) => a + b);
    final other = day.appMilliseconds['other']!;
    return <String, Object?>{
      'feature_version': featureVersion,
      'study_day': day.studyDay,
      'local_date': day.localDate,
      'screen_coverage_reasons': [
        if (day.screenEventCount == 0 &&
            day.screenSnapshotCount == 0 &&
            !day.screenObserved)
          'no_screen_records',
        if (day.screenLeftCensoredCount > 0) 'recording_started_mid_state',
        if (day.screenUnpairedOffCount > 0) 'unpaired_screen_off',
        if (day.screenOpenSessionCount > 0) 'session_open_at_export',
        if (day.screenGapCount > 0) 'monitor_or_observation_gap',
      ].join('|'),
      'app_coverage_reasons': [
        if (day.appPartialCoverage) 'os_history_timing_unknown',
        if (day.appMalformedIntervalCount > 0) 'malformed_intervals',
        if (day.appUnverifiableIntervalCount > 0) 'unverifiable_intervals',
        if (day.appOverlappingIntervalCount > 0) 'overlapping_intervals',
        if (day.appIntervalCount == 0 && !day.appObservedCoverage)
          'no_observed_usage_window',
      ].join('|'),
      'step_coverage_reasons': [
        if (day.stepSampleCount == 0) 'no_step_readings',
        if (day.stepStaleSnapshotCount > 0)
          'cached_counter_older_than_10_minutes',
        if (day.stepGapCount > 0) 'monitor_or_observation_gap',
        if (day.stepResetCount > 0) 'counter_reset',
        if (day.stepUnallocatedDelta > 0) 'daily_boundary_allocation_unknown',
        if (day.stepHourlyUnallocatedDelta > 0)
          'hour_boundary_allocation_unknown',
      ].join('|'),
      'screen_event_count': day.screenEventCount,
      'screen_snapshot_count': day.screenSnapshotCount,
      'screen_observed_seconds': day.screenObservedSeconds,
      'screen_left_censored_count': day.screenLeftCensoredCount,
      'screen_unpaired_off_count': day.screenUnpairedOffCount,
      'screen_open_session_count': day.screenOpenSessionCount,
      'screen_gap_count': day.screenGapCount,
      'screen_coverage_state':
          day.screenEventCount == 0 &&
              day.screenSnapshotCount == 0 &&
              !day.screenObserved
          ? 'missing'
          : day.screenUnpairedOffCount > 0 ||
                day.screenOpenSessionCount > 0 ||
                day.screenGapCount > 0 ||
                day.screenLeftCensoredCount > 0
          ? 'partial'
          : 'observed',
      'app_interval_count': day.appIntervalCount,
      'app_duplicate_interval_count': day.appDuplicateIntervalCount,
      'app_malformed_interval_count': day.appMalformedIntervalCount,
      'app_unverifiable_interval_count': day.appUnverifiableIntervalCount,
      'app_overlapping_interval_count': day.appOverlappingIntervalCount,
      'app_classified_seconds': (appTotal - other) / 1000,
      'app_other_seconds': other / 1000,
      'app_classification_coverage': appTotal == 0
          ? null
          : (appTotal - other) / appTotal,
      'app_switching_supported': false,
      'app_coverage_state':
          day.appPartialCoverage ||
              day.appMalformedIntervalCount +
                      day.appUnverifiableIntervalCount +
                      day.appOverlappingIntervalCount >
                  0
          ? 'partial'
          : day.appIntervalCount == 0 && !day.appObservedCoverage
          ? 'missing'
          : 'observed',
      'step_sample_count': day.stepSampleCount,
      'step_stale_snapshot_count': day.stepStaleSnapshotCount,
      'step_reset_count': day.stepResetCount,
      'step_gap_count': day.stepGapCount,
      'step_unallocated_delta': day.stepUnallocatedDelta,
      'step_hourly_unallocated_delta': day.stepHourlyUnallocatedDelta,
      'screen_walking_proxy_supported': false,
      'step_coverage_state': day.stepSampleCount == 0
          ? 'missing'
          : day.stepStaleSnapshotCount > 0 ||
                day.stepGapCount > 0 ||
                day.stepResetCount > 0 ||
                day.stepUnallocatedDelta > 0 ||
                day.stepHourlyUnallocatedDelta > 0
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
    void Function(_DayBucket day, _HourBucket hour, int duration) add, {
    bool preciseMilliseconds = false,
  }) {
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
      // Round the elapsed total, not each slice: subsecond boundaries must
      // neither stop allocation nor lose one second per crossed hour.
      final allocatedDuration = preciseMilliseconds
          ? end.difference(cursor).inMilliseconds
          : end.difference(interval.startUtc).inSeconds -
                cursor.difference(interval.startUtc).inSeconds;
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
      add(day, hour, allocatedDuration);
      cursor = end;
    }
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
  bool screenObserved = false;
  bool stepObserved = false;
  int screenEventCount = 0;
  int screenUnlockCount = 0;
  int screenUnpairedOffCount = 0;
  int screenOpenSessionCount = 0;
  int screenGapCount = 0;
  int screenOnSeconds = 0;
  int screenMorningSeconds = 0;
  int screenAfternoonSeconds = 0;
  int screenEveningSeconds = 0;
  int screenLateNightSeconds = 0;
  final List<int> screenSessionDurations = <int>[];
  final Map<String, int> appMilliseconds = <String, int>{
    for (final category in SensingFeatureDeriver._categories) category: 0,
  };
  bool appObservedCoverage = false;
  bool appPartialCoverage = false;
  int get appRejectedIntervalCount =>
      appMalformedIntervalCount +
      appUnverifiableIntervalCount +
      appOverlappingIntervalCount;
  bool get appHasValue =>
      appIntervalCount > 0 ||
      (appObservedCoverage &&
          !appPartialCoverage &&
          appRejectedIntervalCount == 0);
  int appIntervalCount = 0;
  int appDuplicateIntervalCount = 0;
  int appMalformedIntervalCount = 0;
  int appUnverifiableIntervalCount = 0;
  int appOverlappingIntervalCount = 0;
  int stepSampleCount = 0;
  int stepStaleSnapshotCount = 0;
  int screenSnapshotCount = 0;
  int screenObservedSeconds = 0;
  int screenLeftCensoredCount = 0;
  int stepDelta = 0;
  int stepResetCount = 0;
  int stepGapCount = 0;
  int stepUnallocatedDelta = 0;
  int stepHourlyUnallocatedDelta = 0;
  int batterySampleCount = 0;
  int connectivitySampleCount = 0;
  int heartbeatCount = 0;
}

final class _HourBucket {
  bool appPartialCoverage = false;
  int appIntervalCount = 0;
  bool get appHasValue =>
      appIntervalCount > 0 || (appObservedCoverage && !appPartialCoverage);
  bool screenObserved = false;
  bool stepObserved = false;
  bool appObservedCoverage = false;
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
  final Map<String, int> appMilliseconds = <String, int>{
    for (final category in SensingFeatureDeriver._categories) category: 0,
  };
}

final class _UsageInterval {
  _UsageInterval(this.event, this.category, this.interval);
  final StudyEvent event;
  final String category;
  final _Interval interval;
  bool conflicting = false;
}
