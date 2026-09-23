import 'dart:math' as math;

enum PvtClassification { valid, lapse, falseStart, omission }

final class PvtProtocol {
  const PvtProtocol({
    required this.practiceDuration,
    required this.scoredDuration,
    required this.minimumDelay,
    required this.maximumDelay,
    required this.responseTimeout,
    required this.lapseThresholdMs,
    this.falseStartFeedback = const Duration(milliseconds: 500),
    this.responseFeedback = const Duration(seconds: 1),
  });
  static const standard = PvtProtocol(
    practiceDuration: Duration(seconds: 10),
    scoredDuration: Duration(minutes: 3),
    minimumDelay: Duration.zero,
    maximumDelay: Duration(seconds: 4),
    responseTimeout: Duration(seconds: 30),
    lapseThresholdMs: 355,
  );
  final Duration practiceDuration,
      scoredDuration,
      minimumDelay,
      maximumDelay,
      responseTimeout;
  final int lapseThresholdMs;
  final Duration falseStartFeedback, responseFeedback;
}

final class PvtClassifier {
  static PvtClassification classify({
    int? responseMs,
    bool premature = false,
    bool omitted = false,
  }) {
    if (premature) {
      return PvtClassification.falseStart;
    }
    if (omitted) {
      return PvtClassification.omission;
    }
    if (responseMs == null || responseMs < 0) {
      throw ArgumentError('responseMs is required');
    }
    return responseMs <= PvtProtocol.standard.lapseThresholdMs
        ? PvtClassification.valid
        : PvtClassification.lapse;
  }
}

final class PvtTrial {
  const PvtTrial({
    this.responseMs,
    required this.classification,
    this.delayMs,
    this.targetOnsetMonotonicMs,
    this.sourceTimestamp,
    this.utcTimestamp,
    this.sourceOffsetMinutes,
  });
  final int? responseMs;
  final int? delayMs;
  final int? targetOnsetMonotonicMs;
  final String? sourceTimestamp, utcTimestamp;
  final int? sourceOffsetMinutes;
  final PvtClassification classification;
  Map<String, Object?> toJson() => <String, Object?>{
    'classification': classification.name,
    if (responseMs != null) 'response_ms': responseMs,
    if (delayMs != null) 'delay_ms': delayMs,
    if (targetOnsetMonotonicMs != null)
      'target_onset_monotonic_ms': targetOnsetMonotonicMs,
    if (sourceTimestamp != null) 'source_timestamp': sourceTimestamp,
    if (utcTimestamp != null) 'utc_timestamp': utcTimestamp,
    if (sourceOffsetMinutes != null)
      'source_offset_minutes': sourceOffsetMinutes,
  };
}

final class PvtSummary {
  const PvtSummary({
    required this.validResponseCount,
    required this.trialCount,
    required this.meanResponseMs,
    required this.medianResponseMs,
    required this.standardDeviationMs,
    required this.reciprocalSpeed,
    required this.lapseCount,
    required this.falseStartCount,
    required this.omissionCount,
    required this.lapseRate,
    required this.fastest10PercentMeanMs,
    required this.slowest10PercentMeanMs,
  });
  factory PvtSummary.fromTrials(Iterable<PvtTrial> trials) {
    final all = trials.toList();
    final values =
        all
            .where(
              (t) =>
                  t.responseMs != null &&
                  (t.classification == PvtClassification.valid ||
                      t.classification == PvtClassification.lapse),
            )
            .map((t) => t.responseMs!)
            .toList()
          ..sort();
    if (values.isEmpty) {
      return PvtSummary(
        validResponseCount: 0,
        trialCount: all.length,
        meanResponseMs: 0,
        medianResponseMs: 0,
        standardDeviationMs: 0,
        reciprocalSpeed: 0,
        lapseCount: all
            .where((t) => t.classification == PvtClassification.lapse)
            .length,
        falseStartCount: all
            .where((t) => t.classification == PvtClassification.falseStart)
            .length,
        omissionCount: all
            .where((t) => t.classification == PvtClassification.omission)
            .length,
        lapseRate: 0,
        fastest10PercentMeanMs: 0,
        slowest10PercentMeanMs: 0,
      );
    }
    final mean = values.reduce((a, b) => a + b) / values.length;
    final median = values.length.isOdd
        ? values[values.length ~/ 2].toDouble()
        : (values[values.length ~/ 2 - 1] + values[values.length ~/ 2]) / 2;
    final variance =
        values.map((v) => math.pow(v - mean, 2)).reduce((a, b) => a + b) /
        values.length;
    final decileCount = math.max(1, (values.length * 0.1).ceil());
    double average(Iterable<int> input) =>
        input.reduce((a, b) => a + b) / input.length;
    final lapseCount = all
        .where((t) => t.classification == PvtClassification.lapse)
        .length;
    return PvtSummary(
      validResponseCount: values.length,
      trialCount: all.length,
      meanResponseMs: mean,
      medianResponseMs: median,
      standardDeviationMs: math.sqrt(variance),
      reciprocalSpeed:
          values.map((v) => 1000 / v).reduce((a, b) => a + b) / values.length,
      lapseCount: lapseCount,
      falseStartCount: all
          .where((t) => t.classification == PvtClassification.falseStart)
          .length,
      omissionCount: all
          .where((t) => t.classification == PvtClassification.omission)
          .length,
      lapseRate: lapseCount / values.length,
      fastest10PercentMeanMs: average(values.take(decileCount)),
      slowest10PercentMeanMs: average(values.skip(values.length - decileCount)),
    );
  }
  final int trialCount,
      validResponseCount,
      lapseCount,
      falseStartCount,
      omissionCount;
  final double meanResponseMs,
      medianResponseMs,
      standardDeviationMs,
      reciprocalSpeed,
      lapseRate,
      fastest10PercentMeanMs,
      slowest10PercentMeanMs;
  Map<String, Object?> toJson() => <String, Object?>{
    'trial_count': trialCount,
    'valid_response_count': validResponseCount,
    'mean_response_ms': meanResponseMs,
    'median_response_ms': medianResponseMs,
    'standard_deviation_ms': standardDeviationMs,
    'reciprocal_speed': reciprocalSpeed,
    'lapse_count': lapseCount,
    'lapse_rate': lapseRate,
    'fastest_10_percent_mean_ms': fastest10PercentMeanMs,
    'slowest_10_percent_mean_ms': slowest10PercentMeanMs,
    'false_start_count': falseStartCount,
    'omission_count': omissionCount,
  };
}

final class PvtSessionResult {
  PvtSessionResult(List<PvtTrial> trials)
    : trials = List.unmodifiable(trials),
      summary = PvtSummary.fromTrials(trials);
  final List<PvtTrial> trials;
  final PvtSummary summary;
}
