import 'package:dwie_cams_app/study/pvt.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('uses approved timing and classification boundaries', () {
    expect(PvtClassifier.classify(responseMs: 100), PvtClassification.valid);
    expect(PvtClassifier.classify(responseMs: 355), PvtClassification.valid);
    expect(PvtClassifier.classify(responseMs: 356), PvtClassification.lapse);
    expect(
      PvtClassifier.classify(premature: true),
      PvtClassification.falseStart,
    );
    expect(PvtClassifier.classify(omitted: true), PvtClassification.omission);
    expect(PvtProtocol.standard.scoredDuration, const Duration(minutes: 3));
    expect(PvtProtocol.standard.practiceDuration, const Duration(seconds: 10));
    expect(
      PvtProtocol.standard.falseStartFeedback,
      const Duration(milliseconds: 500),
    );
    expect(PvtProtocol.standard.responseFeedback, const Duration(seconds: 1));
  });
  test('summarizes scored response trials', () {
    final summary = PvtSummary.fromTrials(<PvtTrial>[
      PvtTrial(responseMs: 200, classification: PvtClassification.valid),
      PvtTrial(responseMs: 300, classification: PvtClassification.valid),
      PvtTrial(responseMs: 500, classification: PvtClassification.lapse),
      const PvtTrial(classification: PvtClassification.falseStart),
      const PvtTrial(classification: PvtClassification.omission),
    ]);
    expect(summary.validResponseCount, 3);
    expect(summary.trialCount, 5);
    expect(summary.meanResponseMs, closeTo(1000 / 3, 0.001));
    expect(summary.medianResponseMs, 300);
    expect(summary.lapseCount, 1);
    expect(summary.lapseRate, closeTo(1 / 3, 0.001));
    expect(summary.fastest10PercentMeanMs, 200);
    expect(summary.slowest10PercentMeanMs, 500);
    expect(summary.falseStartCount, 1);
    expect(summary.omissionCount, 1);
  });
}
