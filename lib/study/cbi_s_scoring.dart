import 'cbi_s_instrument.dart';

final class CbiSScores {
  const CbiSScores({
    required this.primaryRefinedTotal,
    required this.exploratoryFullTotal,
    required this.primarySubscales,
    required this.exploratorySubscales,
  });
  final double primaryRefinedTotal;
  final double exploratoryFullTotal;
  final Map<CbiSDomain, double> primarySubscales;
  final Map<CbiSDomain, double> exploratorySubscales;
  Map<String, Object?> toJson() => <String, Object?>{
    'primary_refined_total': primaryRefinedTotal,
    'exploratory_full_total': exploratoryFullTotal,
    'primary_subscales': {
      for (final e in primarySubscales.entries) e.key.name: e.value,
    },
    'exploratory_subscales': {
      for (final e in exploratorySubscales.entries) e.key.name: e.value,
    },
  };
}

abstract final class CbiSScorer {
  static const scoringVersion = 'cbi-s-scoring-v1';
  static final List<int> primaryItemNumbers = List<int>.unmodifiable([
    for (var i = 1; i <= 25; i++)
      if (i != 10 && i != 22) i,
  ]);
  static double mappedValue({
    required int item,
    required int response,
    bool reverse = false,
  }) {
    if (item < 1 || item > 25 || response < 1 || response > 5) {
      throw ArgumentError('Invalid CBI-S response');
    }
    final value = (response - 1) * 25.0;
    return reverse ? 100 - value : value;
  }

  static CbiSScores score(Map<int, int> responses) {
    if (responses.length != 25 ||
        responses.keys.any((i) => i < 1 || i > 25) ||
        responses.values.any((v) => v < 1 || v > 5)) {
      throw ArgumentError('All 25 CBI-S responses are required');
    }
    double mean(Iterable<int> items, {bool reverse10 = false}) =>
        items
            .map(
              (i) => mappedValue(
                item: i,
                response: responses[i]!,
                reverse: reverse10 && i == 10,
              ),
            )
            .reduce((a, b) => a + b) /
        items.length;
    Map<CbiSDomain, double> subscales(
      Iterable<int> items, {
      bool reverse10 = false,
    }) => {
      for (final domain in CbiSDomain.values)
        domain: mean(
          items.where((i) => CbiSInstrument.questions[i - 1].domain == domain),
          reverse10: reverse10,
        ),
    };
    return CbiSScores(
      primaryRefinedTotal: mean(primaryItemNumbers),
      exploratoryFullTotal: mean([
        for (var i = 1; i <= 25; i++) i,
      ], reverse10: true),
      primarySubscales: subscales(primaryItemNumbers),
      exploratorySubscales: subscales([
        for (var i = 1; i <= 25; i++) i,
      ], reverse10: true),
    );
  }
}
