import 'dart:math';

enum FlankerCondition { congruent, incongruent }

enum ArrowDirection { left, right }

final class FlankerProtocol {
  const FlankerProtocol({
    required this.fixationDuration,
    required this.responseDeadline,
    required this.interTrialInterval,
    required this.practiceTrials,
    required this.scoredDuration,
    this.practiceFeedback = const Duration(milliseconds: 500),
  });
  static const standard = FlankerProtocol(
    fixationDuration: Duration(milliseconds: 500),
    responseDeadline: Duration(milliseconds: 1500),
    interTrialInterval: Duration(milliseconds: 300),
    practiceTrials: 10,
    scoredDuration: Duration(minutes: 3),
  );
  final Duration fixationDuration,
      responseDeadline,
      interTrialInterval,
      scoredDuration;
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
  List<FlankerTrialSpec> generate(int count) {
    final result = <FlankerTrialSpec>[];
    while (result.length < count) {
      final block = <FlankerTrialSpec>[
        for (final direction in ArrowDirection.values)
          for (final condition in FlankerCondition.values)
            ...List<FlankerTrialSpec>.filled(
              2,
              FlankerTrialSpec(condition: condition, direction: direction),
            ),
      ];
      do {
        block.shuffle(_random);
      } while (!_valid(result, block));
      result.addAll(block.take(count - result.length));
    }
    return List.unmodifiable(result);
  }

  bool _valid(List<FlankerTrialSpec> prior, List<FlankerTrialSpec> block) {
    final all = <FlankerTrialSpec>[...prior.takeLast(3), ...block];
    for (var i = 3; i < all.length; i++) {
      if (all.sublist(i - 3, i + 1).map((e) => e.direction).toSet().length ==
              1 ||
          all.sublist(i - 3, i + 1).map((e) => e.condition).toSet().length ==
              1) {
        return false;
      }
    }
    return true;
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

extension<T> on Iterable<T> {
  Iterable<T> takeLast(int count) {
    final list = toList();
    return list.skip(list.length > count ? list.length - count : 0);
  }
}

final class FlankerTrial {
  const FlankerTrial({
    required this.condition,
    required this.direction,
    required this.correct,
    this.responseMs,
    this.omitted = false,
    this.stimulusOnsetMonotonicMs,
    this.sourceTimestamp,
    this.utcTimestamp,
    this.sourceOffsetMinutes,
  });
  final FlankerCondition condition;
  final ArrowDirection direction;
  final bool correct, omitted;
  final int? responseMs;
  final int? stimulusOnsetMonotonicMs;
  final String? sourceTimestamp, utcTimestamp;
  final int? sourceOffsetMinutes;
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
    if (responseMs != null) 'response_ms': responseMs,
    if (stimulusOnsetMonotonicMs != null)
      'stimulus_onset_monotonic_ms': stimulusOnsetMonotonicMs,
    if (sourceTimestamp != null) 'source_timestamp': sourceTimestamp,
    if (utcTimestamp != null) 'utc_timestamp': utcTimestamp,
    if (sourceOffsetMinutes != null)
      'source_offset_minutes': sourceOffsetMinutes,
  };
}

final class FlankerSummary {
  const FlankerSummary({
    required this.overallAccuracy,
    required this.congruentAccuracy,
    required this.incongruentAccuracy,
    required this.congruentMedianMs,
    required this.incongruentMedianMs,
    required this.rtInterferenceMs,
    required this.accuracyInterference,
    required this.omissionCount,
    required this.excludedTrialCount,
  });
  factory FlankerSummary.fromTrials(
    List<FlankerTrial> trials, {
    int excludedTrialCount = 0,
  }) {
    double accuracy(FlankerCondition? c) {
      final chosen = trials
          .where((t) => c == null || t.condition == c)
          .toList();
      return chosen.isEmpty
          ? 0
          : chosen.where((t) => t.correct).length / chosen.length;
    }

    double median(FlankerCondition c) {
      final values =
          trials
              .where(
                (t) => t.condition == c && t.correct && t.responseMs != null,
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
        cm = median(FlankerCondition.congruent),
        im = median(FlankerCondition.incongruent);
    return FlankerSummary(
      overallAccuracy: accuracy(null),
      congruentAccuracy: ca,
      incongruentAccuracy: ia,
      congruentMedianMs: cm,
      incongruentMedianMs: im,
      rtInterferenceMs: im - cm,
      accuracyInterference: ca - ia,
      omissionCount: trials.where((t) => t.omitted).length,
      excludedTrialCount: excludedTrialCount,
    );
  }
  final double overallAccuracy,
      congruentAccuracy,
      incongruentAccuracy,
      congruentMedianMs,
      incongruentMedianMs,
      rtInterferenceMs,
      accuracyInterference;
  final int omissionCount, excludedTrialCount;
  Map<String, Object?> toJson() => <String, Object?>{
    'overall_accuracy': overallAccuracy,
    'congruent_accuracy': congruentAccuracy,
    'incongruent_accuracy': incongruentAccuracy,
    'congruent_median_ms': congruentMedianMs,
    'incongruent_median_ms': incongruentMedianMs,
    'rt_interference_ms': rtInterferenceMs,
    'accuracy_interference': accuracyInterference,
    'omission_count': omissionCount,
    'excluded_trial_count': excludedTrialCount,
  };
}
