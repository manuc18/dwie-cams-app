import 'package:dwie_cams_app/study/pss10_instrument.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('contains the supplied ten PSS prompts and five response anchors', () {
    expect(Pss10Instrument.items, hasLength(10));
    expect(
      Pss10Instrument.items.first.prompt,
      contains('happened unexpectedly'),
    );
    expect(
      Pss10Instrument.items[3].prompt,
      contains('confident about your ability'),
    );
    expect(Pss10Instrument.items.last.prompt, contains('piling up so high'));
    expect(Pss10Instrument.anchors, const <int, String>{
      0: 'Never',
      1: 'Almost Never',
      2: 'Sometimes',
      3: 'Fairly Often',
      4: 'Very Often',
    });
    expect(
      Pss10Instrument.items
          .where((item) => item.reverseScored)
          .map((item) => item.number),
      <int>[4, 5, 7, 8],
    );
    expect(Pss10Instrument.instrumentVersion, 'pss-10-en-v1');
    expect(Pss10Instrument.scoringVersion, 'pss-10-sum-v1');
  });

  test('scores the full zero-to-forty range with reverse scoring', () {
    final allZero = Pss10Response(<int, int>{
      for (var item = 1; item <= 10; item++) item: 0,
    });
    final allFour = Pss10Response(<int, int>{
      for (var item = 1; item <= 10; item++) item: 4,
    });
    expect(allZero.totalScore, 16);
    expect(allFour.totalScore, 24);

    final minimum = Pss10Response(<int, int>{
      for (var item = 1; item <= 10; item++)
        item: <int>{4, 5, 7, 8}.contains(item) ? 4 : 0,
    });
    final maximum = Pss10Response(<int, int>{
      for (var item = 1; item <= 10; item++)
        item: <int>{4, 5, 7, 8}.contains(item) ? 0 : 4,
    });
    expect(minimum.totalScore, 0);
    expect(maximum.totalScore, 40);
  });

  test('rejects incomplete and out-of-range responses', () {
    expect(() => Pss10Response(const <int, int>{1: 0}), throwsArgumentError);
    expect(
      () => Pss10Response(<int, int>{
        for (var item = 1; item <= 10; item++) item: item == 10 ? 5 : 0,
      }),
      throwsArgumentError,
    );
  });
}
