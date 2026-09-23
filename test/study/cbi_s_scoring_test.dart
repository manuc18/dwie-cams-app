import 'package:dwie_cams_app/study/cbi_s_scoring.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('maps responses and applies only the exploratory reverse key', () {
    expect(CbiSScorer.mappedValue(item: 1, response: 5), 100);
    expect(CbiSScorer.mappedValue(item: 10, response: 5, reverse: true), 0);
    expect(CbiSScorer.primaryItemNumbers, isNot(contains(10)));
    expect(CbiSScorer.primaryItemNumbers, isNot(contains(22)));
  });
  test('scores complete responses without imputation', () {
    final scores = CbiSScorer.score(<int, int>{
      for (var i = 1; i <= 25; i++) i: 3,
    });
    expect(scores.primaryRefinedTotal, 50);
    expect(scores.exploratoryFullTotal, 50);
    expect(() => CbiSScorer.score(<int, int>{1: 3}), throwsArgumentError);
  });
}
