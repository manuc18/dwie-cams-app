import 'package:dwie_cams_app/study/pvt.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('uses approved timing and classification boundaries', () {
    expect(
      PvtClassifier.classify(responseMs: 99),
      PvtClassification.falseStart,
    );
    expect(PvtClassifier.classify(responseMs: 100), PvtClassification.valid);
    expect(PvtClassifier.classify(responseMs: 354), PvtClassification.valid);
    expect(PvtClassifier.classify(responseMs: 355), PvtClassification.lapse);
    expect(
      PvtClassifier.classify(premature: true),
      PvtClassification.falseStart,
    );
    expect(PvtClassifier.classify(omitted: true), PvtClassification.omission);
    expect(PvtProtocol.standard.minimumDelay, Duration.zero);
    expect(PvtProtocol.standard.maximumDelay, const Duration(seconds: 3));
    expect(PvtProtocol.standard.responseTimeout, const Duration(seconds: 30));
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
    expect(summary.overallPerformanceScore, closeTo(0.6, 0.001));
    expect(summary.toJson(), containsPair('overall_performance_score', 0.6));
  });

  test('serializes complete trial timing for reproducible analysis', () {
    const trial = PvtTrial(
      trialIndex: 7,
      responseMs: 30000,
      classification: PvtClassification.omission,
      delayMs: 1250,
      targetOnsetMonotonicMs: 4500,
      responseMonotonicMs: 34500,
      sourceTimestamp: '2026-12-01T08:00:00.000+05:30',
      utcTimestamp: '2026-12-01T02:30:00.000Z',
      sourceOffsetMinutes: 330,
    );

    expect(trial.toJson(), <String, Object?>{
      'trial_index': 7,
      'classification': 'omission',
      'response_ms': 30000,
      'delay_ms': 1250,
      'target_onset_monotonic_ms': 4500,
      'response_monotonic_ms': 34500,
      'source_timestamp': '2026-12-01T08:00:00.000+05:30',
      'utc_timestamp': '2026-12-01T02:30:00.000Z',
      'source_offset_minutes': 330,
    });
  });
}
