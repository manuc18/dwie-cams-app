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
  const PvtTrial({this.responseMs, required this.classification, this.delayMs});
  final int? responseMs;
  final int? delayMs;
  final PvtClassification classification;
  Map<String, Object?> toJson() => <String, Object?>{
    'classification': classification.name,
    if (responseMs != null) 'response_ms': responseMs,
    if (delayMs != null) 'delay_ms': delayMs,
  };
}

final class PvtSummary {
  const PvtSummary({
    required this.validResponseCount,
    required this.meanResponseMs,
    required this.medianResponseMs,
    required this.standardDeviationMs,
    required this.reciprocalSpeed,
    required this.lapseCount,
    required this.falseStartCount,
    required this.omissionCount,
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
      );
    }
    final mean = values.reduce((a, b) => a + b) / values.length;
    final median = values.length.isOdd
        ? values[values.length ~/ 2].toDouble()
        : (values[values.length ~/ 2 - 1] + values[values.length ~/ 2]) / 2;
    final variance =
        values.map((v) => math.pow(v - mean, 2)).reduce((a, b) => a + b) /
        values.length;
    return PvtSummary(
      validResponseCount: values.length,
      meanResponseMs: mean,
      medianResponseMs: median,
      standardDeviationMs: math.sqrt(variance),
      reciprocalSpeed:
          values.map((v) => 1000 / v).reduce((a, b) => a + b) / values.length,
      lapseCount: all
          .where((t) => t.classification == PvtClassification.lapse)
          .length,
      falseStartCount: all
          .where((t) => t.classification == PvtClassification.falseStart)
          .length,
      omissionCount: all
          .where((t) => t.classification == PvtClassification.omission)
          .length,
    );
  }
  final int validResponseCount, lapseCount, falseStartCount, omissionCount;
  final double meanResponseMs,
      medianResponseMs,
      standardDeviationMs,
      reciprocalSpeed;
  Map<String, Object?> toJson() => <String, Object?>{
    'valid_response_count': validResponseCount,
    'mean_response_ms': meanResponseMs,
    'median_response_ms': medianResponseMs,
    'standard_deviation_ms': standardDeviationMs,
    'reciprocal_speed': reciprocalSpeed,
    'lapse_count': lapseCount,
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
