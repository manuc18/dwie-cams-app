import 'package:dwie_cams_app/study/flanker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('generator is deterministic and balances every eight-trial block', () {
    final first = FlankerSequenceGenerator(seed: 42).generate(24);
    final second = FlankerSequenceGenerator(seed: 42).generate(24);
    expect(first, second);
    for (var offset = 0; offset < first.length; offset += 8) {
      final block = first.sublist(offset, offset + 8);
      for (final direction in ArrowDirection.values) {
        for (final condition in FlankerCondition.values) {
          expect(
            block.where(
              (t) => t.direction == direction && t.condition == condition,
            ),
            hasLength(2),
          );
        }
      }
    }
  });
  test('practice consumption cannot shift scored block boundaries', () {
    final sequences = FlankerSequences.generate(
      seed: 42,
      practiceCount: 10,
      scoredCount: 24,
    );
    expect(sequences.practice, hasLength(10));
    for (var offset = 0; offset < sequences.scored.length; offset += 8) {
      final block = sequences.scored.sublist(offset, offset + 8);
      for (final direction in ArrowDirection.values) {
        for (final condition in FlankerCondition.values) {
          expect(
            block.where(
              (trial) =>
                  trial.direction == direction && trial.condition == condition,
            ),
            hasLength(2),
          );
        }
      }
    }
    expect(
      FlankerProtocol.standard.practiceFeedback,
      const Duration(milliseconds: 500),
    );
  });
  test('summary separates accuracy and correct response latency', () {
    final summary = FlankerSummary.fromTrials(<FlankerTrial>[
      FlankerTrial(
        condition: FlankerCondition.congruent,
        direction: ArrowDirection.left,
        correct: true,
        responseMs: 300,
      ),
      FlankerTrial(
        condition: FlankerCondition.congruent,
        direction: ArrowDirection.right,
        correct: true,
        responseMs: 400,
      ),
      FlankerTrial(
        condition: FlankerCondition.incongruent,
        direction: ArrowDirection.left,
        correct: true,
        responseMs: 500,
      ),
      FlankerTrial(
        condition: FlankerCondition.incongruent,
        direction: ArrowDirection.right,
        correct: false,
        responseMs: 600,
      ),
      const FlankerTrial(
        condition: FlankerCondition.incongruent,
        direction: ArrowDirection.right,
        correct: false,
        omitted: true,
      ),
    ]);
    expect(summary.overallAccuracy, 0.6);
    expect(summary.congruentMedianMs, 350);
    expect(summary.incongruentMedianMs, 500);
    expect(summary.rtInterferenceMs, 150);
    expect(summary.omissionCount, 1);
  });
}
