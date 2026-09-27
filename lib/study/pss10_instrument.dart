final class Pss10Item {
  const Pss10Item({
    required this.number,
    required this.prompt,
    this.reverseScored = false,
  });

  final int number;
  final String prompt;
  final bool reverseScored;
}

abstract final class Pss10Instrument {
  static const instrumentVersion = 'pss-10-en-v1';
  static const scoringVersion = 'pss-10-sum-v1';
  static const anchors = <int, String>{
    0: 'Never',
    1: 'Almost Never',
    2: 'Sometimes',
    3: 'Fairly Often',
    4: 'Very Often',
  };
  static const items = <Pss10Item>[
    Pss10Item(
      number: 1,
      prompt:
          'In the last month, how often have you been upset because of something that happened unexpectedly?',
    ),
    Pss10Item(
      number: 2,
      prompt:
          'In the last month, how often have you felt that you were unable to control the important things in your life?',
    ),
    Pss10Item(
      number: 3,
      prompt:
          'In the last month, how often have you felt nervous and stressed?',
    ),
    Pss10Item(
      number: 4,
      prompt:
          'In the last month, how often have you felt confident about your ability to handle your personal problems?',
      reverseScored: true,
    ),
    Pss10Item(
      number: 5,
      prompt:
          'In the last month, how often have you felt that things were going your way?',
      reverseScored: true,
    ),
    Pss10Item(
      number: 6,
      prompt:
          'In the last month, how often have you found that you could not cope with all the things that you had to do?',
    ),
    Pss10Item(
      number: 7,
      prompt:
          'In the last month, how often have you been able to control irritations in your life?',
      reverseScored: true,
    ),
    Pss10Item(
      number: 8,
      prompt:
          'In the last month, how often have you felt that you were on top of things?',
      reverseScored: true,
    ),
    Pss10Item(
      number: 9,
      prompt:
          'In the last month, how often have you been angered because of things that were outside of your control?',
    ),
    Pss10Item(
      number: 10,
      prompt:
          'In the last month, how often have you felt difficulties were piling up so high that you could not overcome them?',
    ),
  ];
}

final class Pss10Response {
  Pss10Response(Map<int, int> responses)
    : responses = Map<int, int>.unmodifiable(responses) {
    final expected = Pss10Instrument.items.map((item) => item.number).toSet();
    if (responses.keys.toSet().difference(expected).isNotEmpty ||
        expected.difference(responses.keys.toSet()).isNotEmpty ||
        responses.values.any((value) => value < 0 || value > 4)) {
      throw ArgumentError.value(responses, 'responses');
    }
  }

  final Map<int, int> responses;

  int get totalScore => Pss10Instrument.items.fold<int>(0, (sum, item) {
    final response = responses[item.number]!;
    return sum + (item.reverseScored ? 4 - response : response);
  });

  Map<String, Object?> toJson() => <String, Object?>{
    'instrument_version': Pss10Instrument.instrumentVersion,
    'scoring_version': Pss10Instrument.scoringVersion,
    'responses': <String, int>{
      for (final entry in responses.entries) entry.key.toString(): entry.value,
    },
    'total_score': totalScore,
  };
}
