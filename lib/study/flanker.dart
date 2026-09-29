import 'dart:math';

enum FlankerCondition { congruent, incongruent }

enum ArrowDirection { left, right }

final class FlankerProtocol {
  const FlankerProtocol({
    required this.fixationDuration,
    required this.responseDeadline,
    required this.practiceTrials,
    required this.scoredDuration,
    this.practiceFeedback = const Duration(milliseconds: 500),
  });
  static const standard = FlankerProtocol(
    fixationDuration: Duration(milliseconds: 800),
    responseDeadline: Duration(milliseconds: 1500),
    practiceTrials: 10,
    scoredDuration: Duration(minutes: 3),
  );
  final Duration fixationDuration, responseDeadline, scoredDuration;
  final int practiceTrials;
  final Duration practiceFeedback;
}

final class FlankerTrialSpec {
  const FlankerTrialSpec({required this.condition, required this.direction});
  final FlankerCondition condition;
  final ArrowDirection direction;
  @override
  bool operator ==(Object other) =>
      other is FlankerTrialSpec &&
      other.condition == condition &&
      other.direction == direction;
  @override
  int get hashCode => Object.hash(condition, direction);
}

final class FlankerSequenceGenerator {
  FlankerSequenceGenerator({required this.seed}) : _random = Random(seed);
  final int seed;
  final Random _random;
  final List<FlankerTrialSpec> _trials = <FlankerTrialSpec>[];

  FlankerTrialSpec trialAt(int index) {
    if (index < 0) throw RangeError.index(index, _trials);
    while (_trials.length <= index) {
      _appendBalancedBlock();
    }
    return _trials[index];
  }

  List<FlankerTrialSpec> generate(int count) {
    if (count <= 0) return const <FlankerTrialSpec>[];
    trialAt(count - 1);
    return List<FlankerTrialSpec>.unmodifiable(_trials.take(count));
  }

  void _appendBalancedBlock() {
    final cells = <FlankerTrialSpec>[
      for (final condition in FlankerCondition.values)
        for (final direction in ArrowDirection.values)
          FlankerTrialSpec(condition: condition, direction: direction),
    ];
    for (var attempt = 0; attempt < 100; attempt++) {
      cells.shuffle(_random);
      final candidate = <FlankerTrialSpec>[..._trials.takeLast(3), ...cells];
      if (_longestRun(candidate.map((trial) => trial.condition)) <= 3 &&
          _longestRun(candidate.map((trial) => trial.direction)) <= 3) {
        _trials.addAll(cells);
        return;
      }
    }
    throw StateError('Unable to generate a balanced Flanker block.');
  }
}

extension _LastItems<T> on List<T> {
  Iterable<T> takeLast(int count) => skip(max(0, length - count));
}

int _longestRun<T>(Iterable<T> values) {
  T? previous;
  var run = 0;
  var longest = 0;
  for (final value in values) {
    run = value == previous ? run + 1 : 1;
    previous = value;
    longest = max(longest, run);
  }
  return longest;
}

final class FlankerSequences {
  const FlankerSequences({required this.practice, required this.scored});
  factory FlankerSequences.generate({
    required int seed,
    required int practiceCount,
  }) => FlankerSequences(
    practice: FlankerSequenceGenerator(seed: seed).generate(practiceCount),
    scored: FlankerSequenceGenerator(seed: seed ^ 0x5f3759df),
  );
  final List<FlankerTrialSpec> practice;
  final FlankerSequenceGenerator scored;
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
