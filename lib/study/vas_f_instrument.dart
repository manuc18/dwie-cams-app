import 'lab_assessment.dart';

enum VasFDomain { fatigue, energy }

final class VasFItem {
  const VasFItem({
    required this.number,
    required this.leftAnchor,
    required this.rightAnchor,
    required this.domain,
  });

  final int number;
  final String leftAnchor, rightAnchor;
  final VasFDomain domain;
}

abstract final class VasFInstrument {
  static const instrumentVersion = 'vas-f-electronic-0-100-v1';
  static const scoringVersion = 'vas-f-subscale-mean-v1';
  static const items = <VasFItem>[
    VasFItem(
      number: 1,
      leftAnchor: 'Not at all tired',
      rightAnchor: 'Extremely tired',
      domain: VasFDomain.fatigue,
    ),
    VasFItem(
      number: 2,
      leftAnchor: 'Not at all sleepy',
      rightAnchor: 'Extremely sleepy',
      domain: VasFDomain.fatigue,
    ),
    VasFItem(
      number: 3,
      leftAnchor: 'Not at all drowsy',
      rightAnchor: 'Extremely drowsy',
      domain: VasFDomain.fatigue,
    ),
    VasFItem(
      number: 4,
      leftAnchor: 'Not at all fatigued',
      rightAnchor: 'Extremely fatigued',
      domain: VasFDomain.fatigue,
    ),
    VasFItem(
      number: 5,
      leftAnchor: 'Not at all worn out',
      rightAnchor: 'Extremely worn out',
      domain: VasFDomain.fatigue,
    ),
    VasFItem(
      number: 6,
      leftAnchor: 'Not at all energetic',
      rightAnchor: 'Extremely energetic',
      domain: VasFDomain.energy,
    ),
    VasFItem(
      number: 7,
      leftAnchor: 'Not at all active',
      rightAnchor: 'Extremely active',
      domain: VasFDomain.energy,
    ),
    VasFItem(
      number: 8,
      leftAnchor: 'Not at all vigorous',
      rightAnchor: 'Extremely vigorous',
      domain: VasFDomain.energy,
    ),
    VasFItem(
      number: 9,
      leftAnchor: 'Not at all efficient',
      rightAnchor: 'Extremely efficient',
      domain: VasFDomain.energy,
    ),
    VasFItem(
      number: 10,
      leftAnchor: 'Not at all lively',
      rightAnchor: 'Extremely lively',
      domain: VasFDomain.energy,
    ),
    VasFItem(
      number: 11,
      leftAnchor: 'Not at all bushed',
      rightAnchor: 'Totally bushed',
      domain: VasFDomain.fatigue,
    ),
    VasFItem(
      number: 12,
      leftAnchor: 'Not at all exhausted',
      rightAnchor: 'Totally exhausted',
      domain: VasFDomain.fatigue,
    ),
    VasFItem(
      number: 13,
      leftAnchor: 'Keeping my eyes open is no effort at all',
      rightAnchor: 'Keeping my eyes open is a tremendous chore',
      domain: VasFDomain.fatigue,
    ),
    VasFItem(
      number: 14,
      leftAnchor: 'Moving my body is no effort at all',
      rightAnchor: 'Moving my body is a tremendous chore',
      domain: VasFDomain.fatigue,
    ),
    VasFItem(
      number: 15,
      leftAnchor: 'Concentrating is no effort at all',
      rightAnchor: 'Concentrating is a tremendous chore',
      domain: VasFDomain.fatigue,
    ),
    VasFItem(
      number: 16,
      leftAnchor: 'Carrying on a conversation is no effort at all',
      rightAnchor: 'Carrying on a conversation is a tremendous chore',
      domain: VasFDomain.fatigue,
    ),
    VasFItem(
      number: 17,
      leftAnchor: 'I have absolutely no desire to close my eyes',
      rightAnchor: 'I have a tremendous desire to close my eyes',
      domain: VasFDomain.fatigue,
    ),
    VasFItem(
      number: 18,
      leftAnchor: 'I have absolutely no desire to lie down',
      rightAnchor: 'I have a tremendous desire to lie down',
      domain: VasFDomain.fatigue,
    ),
  ];
}

final class VasFResponse {
  factory VasFResponse({
    required LabAssessmentPhase phase,
    required Map<int, num> responses,
  }) {
    if (phase == LabAssessmentPhase.postFirstExperiment) {
      throw ArgumentError.value(phase, 'phase');
    }
    final expected = VasFInstrument.items.map((item) => item.number).toSet();
    if (responses.keys.toSet().difference(expected).isNotEmpty ||
        expected.difference(responses.keys.toSet()).isNotEmpty ||
        responses.values.any(
          (value) => value is! int || value < 0 || value > 100,
        )) {
      throw ArgumentError.value(responses, 'responses');
    }
    return VasFResponse._(
      phase: phase,
      responses: responses.map((key, value) => MapEntry(key, value as int)),
    );
  }

  VasFResponse._({required this.phase, required Map<int, int> responses})
    : responses = Map<int, int>.unmodifiable(responses);

  final LabAssessmentPhase phase;
  final Map<int, int> responses;

  double _mean(VasFDomain domain) {
    final values = VasFInstrument.items
        .where((item) => item.domain == domain)
        .map((item) => responses[item.number]!);
    return values.reduce((first, second) => first + second) / values.length;
  }

  double get fatigueScore => _mean(VasFDomain.fatigue);
  double get energyScore => _mean(VasFDomain.energy);

  Map<String, Object?> toJson() => <String, Object?>{
    'instrument_version': VasFInstrument.instrumentVersion,
    'scoring_version': VasFInstrument.scoringVersion,
    'assessment_phase': phase.name,
    'responses': <String, int>{
      for (final entry in responses.entries) entry.key.toString(): entry.value,
    },
    'fatigue_score': fatigueScore,
    'energy_score': energyScore,
  };
}
