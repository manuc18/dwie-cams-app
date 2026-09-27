import 'package:dwie_cams_app/study/lab_assessment.dart';
import 'package:dwie_cams_app/study/vas_f_instrument.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('contains all supplied VAS-F endpoint pairs and domains', () {
    expect(VasFInstrument.items, hasLength(18));
    expect(
      VasFInstrument.items.map((item) => (item.leftAnchor, item.rightAnchor)),
      <(String, String)>[
        ('Not at all tired', 'Extremely tired'),
        ('Not at all sleepy', 'Extremely sleepy'),
        ('Not at all drowsy', 'Extremely drowsy'),
        ('Not at all fatigued', 'Extremely fatigued'),
        ('Not at all worn out', 'Extremely worn out'),
        ('Not at all energetic', 'Extremely energetic'),
        ('Not at all active', 'Extremely active'),
        ('Not at all vigorous', 'Extremely vigorous'),
        ('Not at all efficient', 'Extremely efficient'),
        ('Not at all lively', 'Extremely lively'),
        ('Not at all bushed', 'Totally bushed'),
        ('Not at all exhausted', 'Totally exhausted'),
        (
          'Keeping my eyes open is no effort at all',
          'Keeping my eyes open is a tremendous chore',
        ),
        (
          'Moving my body is no effort at all',
          'Moving my body is a tremendous chore',
        ),
        (
          'Concentrating is no effort at all',
          'Concentrating is a tremendous chore',
        ),
        (
          'Carrying on a conversation is no effort at all',
          'Carrying on a conversation is a tremendous chore',
        ),
        (
          'I have absolutely no desire to close my eyes',
          'I have a tremendous desire to close my eyes',
        ),
        (
          'I have absolutely no desire to lie down',
          'I have a tremendous desire to lie down',
        ),
      ],
    );
    expect(
      VasFInstrument.items
          .where((item) => item.domain == VasFDomain.fatigue)
          .map((item) => item.number),
      <int>[1, 2, 3, 4, 5, 11, 12, 13, 14, 15, 16, 17, 18],
    );
    expect(
      VasFInstrument.items
          .where((item) => item.domain == VasFDomain.energy)
          .map((item) => item.number),
      <int>[6, 7, 8, 9, 10],
    );
    expect(VasFInstrument.instrumentVersion, 'vas-f-electronic-0-100-v1');
  });

  test('stores integer zero-to-one-hundred values and phase summaries', () {
    final response = VasFResponse(
      phase: LabAssessmentPhase.preExperiment,
      responses: <int, int>{
        for (var item = 1; item <= 18; item++)
          item: item <= 5 || item >= 11 ? 80 : 20,
      },
    );
    expect(response.phase, LabAssessmentPhase.preExperiment);
    expect(response.fatigueScore, 80);
    expect(response.energyScore, 20);
    expect(
      response.toJson(),
      containsPair('scoring_version', 'vas-f-subscale-mean-v1'),
    );
  });

  test('rejects incomplete, non-integer, and out-of-range values', () {
    expect(
      () => VasFResponse(
        phase: LabAssessmentPhase.preExperiment,
        responses: const <int, num>{1: 20},
      ),
      throwsArgumentError,
    );
    expect(
      () => VasFResponse(
        phase: LabAssessmentPhase.postExperiment,
        responses: <int, num>{
          for (var item = 1; item <= 18; item++) item: item == 18 ? 100.0 : 50,
        },
      ),
      throwsArgumentError,
    );
    expect(
      () => VasFResponse(
        phase: LabAssessmentPhase.postExperiment,
        responses: <int, num>{
          for (var item = 1; item <= 18; item++) item: item == 18 ? 101 : 50,
        },
      ),
      throwsArgumentError,
    );
  });
}
