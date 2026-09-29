import 'package:dwie_cams_app/study/flanker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('standard protocol has the approved three-minute timing', () {
    const protocol = FlankerProtocol.standard;
    expect(protocol.fixationDuration, const Duration(milliseconds: 800));
    expect(protocol.responseDeadline, const Duration(milliseconds: 1500));
    expect(protocol.scoredDuration, const Duration(minutes: 3));
    expect(protocol.practiceTrials, 10);
  });

  test('generator is reproducible, balanced, and has constrained runs', () {
    final first = FlankerSequenceGenerator(seed: 42).generate(80);
    final second = FlankerSequenceGenerator(seed: 42).generate(80);
    expect(first, second);
    expect(first, hasLength(80));
    expect(first.toSet(), hasLength(4));
    for (var index = 0; index < first.length; index += 4) {
      expect(first.skip(index).take(4).toSet(), hasLength(4));
    }
    expect(_longestRun(first.map((t) => t.condition)), lessThanOrEqualTo(3));
    expect(_longestRun(first.map((t) => t.direction)), lessThanOrEqualTo(3));
  });

  test('practice generation cannot shift the seeded scored sequence', () {
    final sequences = FlankerSequences.generate(seed: 42, practiceCount: 10);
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
      sequences.scored.generate(80),
      FlankerSequenceGenerator(seed: 42 ^ 0x5f3759df).generate(80),
    );
  });

  test(
    'all complete blocks stay balanced across seeds and arbitrary prefixes',
    () {
      for (var seed = 0; seed < 100; seed++) {
        final generator = FlankerSequenceGenerator(seed: seed);
        for (final count in <int>[1, 2, 3, 4, 10, 50, 80, 225]) {
          final trials = generator.generate(count);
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
            lessThanOrEqualTo(count % 4 == 0 ? 0 : 1),
            reason: 'seed $seed, count $count',
          );
          expect(
            _longestRun(trials.map((t) => t.condition)),
            lessThanOrEqualTo(3),
          );
          expect(
            _longestRun(trials.map((t) => t.direction)),
            lessThanOrEqualTo(3),
          );
        }
      }
    },
  );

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
