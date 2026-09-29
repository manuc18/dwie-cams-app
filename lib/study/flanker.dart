import 'dart:math';

enum FlankerCondition { congruent, incongruent }

enum ArrowDirection { left, right }

final class FlankerProtocol {
  const FlankerProtocol({
    required this.fixationDuration,
    required this.flankerLeadDuration,
    required this.responseDeadline,
    required this.interTrialIntervals,
    required this.practiceTrials,
    required this.scoredTrialCount,
    required this.scoredDuration,
    this.practiceFeedback = const Duration(milliseconds: 500),
  });
  static const standard = FlankerProtocol(
    fixationDuration: Duration(milliseconds: 500),
    flankerLeadDuration: Duration(milliseconds: 100),
    responseDeadline: Duration(milliseconds: 2000),
    interTrialIntervals: <Duration>[
      Duration(milliseconds: 500),
      Duration(milliseconds: 1250),
      Duration(milliseconds: 2000),
    ],
    practiceTrials: 10,
    scoredTrialCount: 50,
    scoredDuration: Duration(minutes: 3),
  );
  final Duration fixationDuration,
      flankerLeadDuration,
      responseDeadline,
      scoredDuration;
  final List<Duration> interTrialIntervals;
  final int practiceTrials, scoredTrialCount;
  final Duration practiceFeedback;

  Duration get interTrialInterval => interTrialIntervals.first;
}

final class FlankerTrialSpec {
  const FlankerTrialSpec({
    required this.condition,
    required this.direction,
    this.interTrialInterval = const Duration(milliseconds: 500),
  });
  final FlankerCondition condition;
  final ArrowDirection direction;
  final Duration interTrialInterval;
  @override
  bool operator ==(Object other) =>
      other is FlankerTrialSpec &&
      other.condition == condition &&
      other.direction == direction &&
      other.interTrialInterval == interTrialInterval;
  @override
  int get hashCode => Object.hash(condition, direction, interTrialInterval);
}

final class FlankerSequenceGenerator {
  FlankerSequenceGenerator({required this.seed}) : _random = Random(seed);
  final int seed;
  final Random _random;
  List<FlankerTrialSpec> generate([int count = 50]) {
    if (count < 1) return const <FlankerTrialSpec>[];
    final incongruentCount = count ~/ 2;
    final congruentCount = count - incongruentCount;
    final leftCount = count ~/ 2;
    final conditions = _constrainedValues(
      FlankerCondition.congruent,
      congruentCount,
      FlankerCondition.incongruent,
      incongruentCount,
    );
    late List<ArrowDirection> directions;
    var balanced = false;
    for (var attempt = 0; attempt < 10000; attempt++) {
      directions = _constrainedValues(
        ArrowDirection.left,
        leftCount,
        ArrowDirection.right,
        count - leftCount,
      );
      final cells = <String, int>{};
      for (var index = 0; index < count; index++) {
        final key = '${conditions[index].name}-${directions[index].name}';
        cells[key] = (cells[key] ?? 0) + 1;
      }
      final values = <int>[
        for (final condition in FlankerCondition.values)
          for (final direction in ArrowDirection.values)
            cells['${condition.name}-${direction.name}'] ?? 0,
      ];
      if (values.reduce(min) + 1 >= values.reduce(max)) {
        balanced = true;
        break;
      }
    }
    if (!balanced) {
      throw StateError('Unable to balance Flanker condition and direction.');
    }
    final intervals = <Duration>[];
    final standardIntervals = FlankerProtocol.standard.interTrialIntervals;
    for (var i = 0; i < count; i++) {
      intervals.add(standardIntervals[i % standardIntervals.length]);
    }
    intervals.shuffle(_random);

    return List.unmodifiable(<FlankerTrialSpec>[
      for (var i = 0; i < count; i++)
        FlankerTrialSpec(
          condition: conditions[i],
          direction: directions[i],
          interTrialInterval: intervals[i],
        ),
    ]);
  }

  List<T> _constrainedValues<T>(
    T first,
    int firstCount,
    T second,
    int secondCount,
  ) {
    for (var attempt = 0; attempt < 10000; attempt++) {
      var firstRemaining = firstCount;
      var secondRemaining = secondCount;
      final result = <T>[];
      while (firstRemaining + secondRemaining > 0) {
        final blocksFirst =
            result.length >= 3 &&
            result.skip(result.length - 3).every((value) => value == first);
        final blocksSecond =
            result.length >= 3 &&
            result.skip(result.length - 3).every((value) => value == second);
        final availableFirst = firstRemaining > 0 && !blocksFirst;
        final availableSecond = secondRemaining > 0 && !blocksSecond;
        if (!availableFirst && !availableSecond) break;
        final chooseFirst =
            availableFirst &&
            (!availableSecond ||
                _random.nextInt(firstRemaining + secondRemaining) <
                    firstRemaining);
        if (chooseFirst) {
          result.add(first);
          firstRemaining--;
        } else {
          result.add(second);
          secondRemaining--;
        }
      }
      if (result.length == firstCount + secondCount) return result;
    }
    throw StateError('Unable to generate a constrained Flanker sequence.');
  }
}

final class FlankerSequences {
  const FlankerSequences({required this.practice, required this.scored});
  factory FlankerSequences.generate({
    required int seed,
    required int practiceCount,
    required int scoredCount,
  }) => FlankerSequences(
    practice: FlankerSequenceGenerator(seed: seed).generate(practiceCount),
    scored: FlankerSequenceGenerator(
      seed: seed ^ 0x5f3759df,
    ).generate(scoredCount),
  );
  final List<FlankerTrialSpec> practice;
  final List<FlankerTrialSpec> scored;
}

final class FlankerTrial {
  const FlankerTrial({
    required this.condition,
    required this.direction,
    required this.correct,
    this.responseMs,
    this.omitted = false,
    this.trialIndex,
    this.flankerOnsetMonotonicMs,
    this.stimulusOnsetMonotonicMs,
    this.responseMonotonicMs,
    this.interTrialIntervalMs,
    this.responseDirection,
    this.sourceTimestamp,
    this.utcTimestamp,
    this.sourceOffsetMinutes,
  });
  final FlankerCondition condition;
  final ArrowDirection direction;
  final bool correct, omitted;
  final int? responseMs, trialIndex;
  final int? flankerOnsetMonotonicMs;
  final int? stimulusOnsetMonotonicMs, responseMonotonicMs;
  final int? interTrialIntervalMs;
  final ArrowDirection? responseDirection;
  final String? sourceTimestamp, utcTimestamp;
  final int? sourceOffsetMinutes;
  bool get anticipated => responseMs != null && responseMs! < 100;
  ArrowDirection get flankerDirection => condition == FlankerCondition.congruent
      ? direction
      : direction == ArrowDirection.left
      ? ArrowDirection.right
      : ArrowDirection.left;
  Map<String, Object?> toJson() => <String, Object?>{
    'condition': condition.name,
    'direction': direction.name,
    'flanker_direction': flankerDirection.name,
    'correct': correct,
    'omitted': omitted,
    'anticipated': anticipated,
    if (trialIndex != null) 'trial_index': trialIndex,
    if (flankerOnsetMonotonicMs != null)
      'flanker_onset_monotonic_ms': flankerOnsetMonotonicMs,
    if (responseMs != null) 'response_ms': responseMs,
    if (stimulusOnsetMonotonicMs != null)
      'stimulus_onset_monotonic_ms': stimulusOnsetMonotonicMs,
    if (responseMonotonicMs != null)
      'response_monotonic_ms': responseMonotonicMs,
    if (interTrialIntervalMs != null)
      'inter_trial_interval_ms': interTrialIntervalMs,
    if (responseDirection != null)
      'response_direction': responseDirection!.name,
    if (sourceTimestamp != null) 'source_timestamp': sourceTimestamp,
    if (utcTimestamp != null) 'utc_timestamp': utcTimestamp,
    if (sourceOffsetMinutes != null)
      'source_offset_minutes': sourceOffsetMinutes,
  };
}

final class FlankerSummary {
  const FlankerSummary({
    required this.correctTrialsPerSecond,
    required this.overallAccuracy,
    required this.overallMedianMs,
    required this.congruentAccuracy,
    required this.incongruentAccuracy,
    required this.congruentMedianMs,
    required this.incongruentMedianMs,
    required this.rtInterferenceMs,
    required this.accuracyInterference,
    required this.anticipationCount,
    required this.omissionCount,
    required this.excludedTrialCount,
  });
  factory FlankerSummary.fromTrials(
    List<FlankerTrial> trials, {
    int excludedTrialCount = 0,
    Duration? scoredElapsed,
  }) {
    bool isCorrect(FlankerTrial trial) =>
        trial.correct && !trial.omitted && !trial.anticipated;

    double accuracy(FlankerCondition? c) {
      final chosen = trials
          .where((t) => c == null || t.condition == c)
          .toList();
      return chosen.isEmpty
          ? 0
          : chosen.where(isCorrect).length / chosen.length;
    }

    double median(FlankerCondition? c) {
      final values =
          trials
              .where(
                (t) =>
                    (c == null || t.condition == c) &&
                    isCorrect(t) &&
                    t.responseMs != null,
              )
              .map((t) => t.responseMs!)
              .toList()
            ..sort();
      if (values.isEmpty) return 0;
      return values.length.isOdd
          ? values[values.length ~/ 2].toDouble()
          : (values[values.length ~/ 2 - 1] + values[values.length ~/ 2]) / 2;
    }

    final ca = accuracy(FlankerCondition.congruent),
        ia = accuracy(FlankerCondition.incongruent),
        om = median(null),
        cm = median(FlankerCondition.congruent),
        im = median(FlankerCondition.incongruent);
    final elapsedSeconds =
        (scoredElapsed?.inMilliseconds ??
            trials.fold<int>(
              0,
              (sum, trial) =>
                  sum +
                  (trial.responseMs ??
                      FlankerProtocol.standard.responseDeadline.inMilliseconds),
            )) /
        1000;
    final correctCount = trials.where(isCorrect).length;
    return FlankerSummary(
      correctTrialsPerSecond: elapsedSeconds == 0
          ? 0
          : correctCount / elapsedSeconds,
      overallAccuracy: accuracy(null),
      overallMedianMs: om,
      congruentAccuracy: ca,
      incongruentAccuracy: ia,
      congruentMedianMs: cm,
      incongruentMedianMs: im,
      rtInterferenceMs: im - cm,
      accuracyInterference: ca - ia,
      anticipationCount: trials.where((t) => t.anticipated).length,
      omissionCount: trials.where((t) => t.omitted).length,
      excludedTrialCount: excludedTrialCount,
    );
  }
  final double correctTrialsPerSecond,
      overallAccuracy,
      overallMedianMs,
      congruentAccuracy,
      incongruentAccuracy,
      congruentMedianMs,
      incongruentMedianMs,
      rtInterferenceMs,
      accuracyInterference;
  final int omissionCount, excludedTrialCount;
  final int anticipationCount;
  double get accuracyCost => accuracyInterference;
  Map<String, Object?> toJson() => <String, Object?>{
    'correct_trials_per_second': correctTrialsPerSecond,
    'overall_accuracy': overallAccuracy,
    'overall_median_ms': overallMedianMs,
    'congruent_accuracy': congruentAccuracy,
    'incongruent_accuracy': incongruentAccuracy,
    'congruent_median_ms': congruentMedianMs,
    'incongruent_median_ms': incongruentMedianMs,
    'rt_interference_ms': rtInterferenceMs,
    'accuracy_interference': accuracyInterference,
    'accuracy_cost': accuracyCost,
    'anticipation_count': anticipationCount,
    'omission_count': omissionCount,
    'excluded_trial_count': excludedTrialCount,
  };
}
