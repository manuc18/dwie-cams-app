import 'package:dwie_cams_app/study/post_task_rating_instrument.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('uses the approved five questions and common 0–4 anchors', () {
    expect(PostTaskRatingInstrument.items, hasLength(5));
    expect(PostTaskRatingInstrument.items.map((item) => item.label), <String>[
      'Perceived stress',
      'Time pressure',
      'Mental demand',
      'Effort',
      'Frustration',
    ]);
    expect(PostTaskRatingInstrument.anchors, <int, String>{
      0: 'Not at all',
      1: 'Slightly',
      2: 'Moderately',
      3: 'Very',
      4: 'Extremely',
    });
  });

  test('requires every item in range and preserves raw ratings', () {
    expect(() => PostTaskRatingResponse(<int, int>{1: 2}), throwsArgumentError);
    expect(
      () => PostTaskRatingResponse(<int, int>{
        for (var item = 1; item <= 5; item++) item: item == 5 ? 5 : 2,
      }),
      throwsArgumentError,
    );
    final response = PostTaskRatingResponse(<int, int>{
      for (var item = 1; item <= 5; item++) item: item - 1,
    });
    expect(response.toJson(), <String, Object?>{
      'instrument_version': PostTaskRatingInstrument.instrumentVersion,
      'task_context': 'firstLabExperiment',
      'responses': <String, int>{'1': 0, '2': 1, '3': 2, '4': 3, '5': 4},
    });
  });
}
