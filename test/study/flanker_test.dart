import 'package:dwie_cams_app/study/flanker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('standard protocol matches the approved arrow matching adaptation', () {
    const protocol = FlankerProtocol.standard;
    expect(protocol.flankerLeadDuration, const Duration(milliseconds: 100));
    expect(protocol.responseDeadline, const Duration(milliseconds: 2000));
    expect(protocol.scoredTrialCount, 50);
    expect(protocol.interTrialIntervals, const <Duration>[
      Duration(milliseconds: 500),
      Duration(milliseconds: 1250),
      Duration(milliseconds: 2000),
    ]);
  });

  test('generator creates a deterministic, balanced 50-trial sequence', () {
    final first = FlankerSequenceGenerator(seed: 42).generate();
    final second = FlankerSequenceGenerator(seed: 42).generate();
    expect(first, second);
    expect(first, hasLength(50));
    expect(
      first.where((t) => t.condition == FlankerCondition.congruent),
      hasLength(25),
    );
    expect(
      first.where((t) => t.condition == FlankerCondition.incongruent),
      hasLength(25),
    );

    final left = first.where((t) => t.direction == ArrowDirection.left).length;
    final right = first.length - left;
    expect((left - right).abs(), lessThanOrEqualTo(1));

    final isiCounts = <Duration, int>{
      for (final isi in FlankerProtocol.standard.interTrialIntervals) isi: 0,
    };
    for (final trial in first) {
      isiCounts[trial.interTrialInterval] =
          isiCounts[trial.interTrialInterval]! + 1;
    }
    final counts = isiCounts.values;
    expect(
      counts.reduce((a, b) => a > b ? a : b) -
          counts.reduce((a, b) => a < b ? a : b),
      lessThanOrEqualTo(1),
    );
    expect(_longestRun(first.map((t) => t.condition)), lessThanOrEqualTo(3));
    expect(_longestRun(first.map((t) => t.direction)), lessThanOrEqualTo(3));
  });

  test('practice generation cannot shift the seeded scored sequence', () {
    final sequences = FlankerSequences.generate(
      seed: 42,
      practiceCount: 10,
      scoredCount: 50,
    );
    expect(sequences.practice, hasLength(10));
    expect(
      sequences.practice.where(
        (trial) => trial.condition == FlankerCondition.congruent,
      ),
      hasLength(5),
    );
    expect(
      sequences.practice.where(
        (trial) => trial.condition == FlankerCondition.incongruent,
      ),
      hasLength(5),
    );
    expect(
      sequences.scored,
      FlankerSequenceGenerator(seed: 42 ^ 0x5f3759df).generate(),
    );
  });

  test('condition and centre direction cells stay balanced across seeds', () {
    for (var seed = 0; seed < 100; seed++) {
      for (final count in <int>[10, 50]) {
        final trials = FlankerSequenceGenerator(seed: seed).generate(count);
        final cells = <String, int>{};
        for (final trial in trials) {
          final key = '${trial.condition.name}-${trial.direction.name}';
          cells[key] = (cells[key] ?? 0) + 1;
        }
        final values = <int>[
          for (final condition in FlankerCondition.values)
            for (final direction in ArrowDirection.values)
              cells['${condition.name}-${direction.name}'] ?? 0,
        ];
        expect(
          values.reduce((a, b) => a > b ? a : b) -
              values.reduce((a, b) => a < b ? a : b),
          lessThanOrEqualTo(1),
          reason: 'seed $seed, count $count',
        );
      }
    }
  });

  test(
    'summary reports throughput, accuracy, interference, and exclusions',
    () {
      final summary = FlankerSummary.fromTrials(<FlankerTrial>[
        const FlankerTrial(
          condition: FlankerCondition.congruent,
          direction: ArrowDirection.left,
          correct: true,
          responseMs: 300,
        ),
        const FlankerTrial(
          condition: FlankerCondition.congruent,
          direction: ArrowDirection.right,
          correct: true,
          responseMs: 500,
        ),
        const FlankerTrial(
          condition: FlankerCondition.incongruent,
          direction: ArrowDirection.left,
          correct: true,
          responseMs: 700,
        ),
        const FlankerTrial(
          condition: FlankerCondition.incongruent,
          direction: ArrowDirection.right,
          correct: false,
          responseMs: 800,
        ),
        const FlankerTrial(
          condition: FlankerCondition.incongruent,
          direction: ArrowDirection.left,
          correct: true,
          responseMs: 80,
        ),
        const FlankerTrial(
          condition: FlankerCondition.incongruent,
          direction: ArrowDirection.right,
          correct: false,
          omitted: true,
        ),
      ], scoredElapsed: const Duration(seconds: 10));

      expect(summary.correctTrialsPerSecond, 0.3);
      expect(summary.overallAccuracy, 0.5);
      expect(summary.congruentAccuracy, 1);
      expect(summary.incongruentAccuracy, 0.25);
      expect(summary.overallMedianMs, 500);
      expect(summary.congruentMedianMs, 400);
      expect(summary.incongruentMedianMs, 700);
      expect(summary.rtInterferenceMs, 300);
      expect(summary.accuracyCost, 0.75);
      expect(summary.anticipationCount, 1);
      expect(summary.omissionCount, 1);
    },
  );
}

int _longestRun<T>(Iterable<T> values) {
  T? previous;
  var current = 0;
  var longest = 0;
  for (final value in values) {
    current = value == previous ? current + 1 : 1;
    previous = value;
    if (current > longest) longest = current;
  }
  return longest;
}
