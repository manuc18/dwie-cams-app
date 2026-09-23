import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../app/app_controller.dart';
import '../../study/pvt.dart';
import '../../study/study_models.dart';
import '../../study/task_schedule.dart';

final class PvtScreen extends StatefulWidget {
  const PvtScreen({
    required this.controller,
    required this.period,
    this.protocol = PvtProtocol.standard,
    this.lockOrientation = true,
    super.key,
  });
  final AppController controller;
  final EmaPeriod period;
  final PvtProtocol protocol;
  final bool lockOrientation;
  @override
  State<PvtScreen> createState() => _PvtScreenState();
}

final class _PvtScreenState extends State<PvtScreen>
    with WidgetsBindingObserver {
  final _random = Random();
  final _trials = <PvtTrial>[];
  Timer? _timer;
  Timer? _phaseTimer;
  Stopwatch? _targetWatch;
  final Stopwatch _sessionWatch = Stopwatch();
  String? _attemptId;
  int? _plannedDelayMs;
  int? _targetOnsetMonotonicMs;
  bool _practice = true, _target = false, _finished = false;
  bool _disposed = false;
  String? _pendingAbortReason;
  String _feedback = 'Tap only when the circle appears';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  Future<void> _start() async {
    if (widget.lockOrientation) {
      await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
        DeviceOrientation.portraitUp,
      ]);
    }
    if (_disposed || _pendingAbortReason != null) {
      await _restoreOrientation();
      return;
    }
    final attemptId = await widget.controller.startAssessment(
      TaskKind.pvt,
      widget.period,
    );
    _attemptId = attemptId;
    if (_disposed || _pendingAbortReason != null) {
      await _abort(_pendingAbortReason ?? 'screen_closed');
      return;
    }
    _sessionWatch.start();
    _schedule();
    _phaseTimer = Timer(widget.protocol.practiceDuration, _beginScoredBlock);
  }

  void _beginScoredBlock() {
    if (!mounted || _finished) return;
    _timer?.cancel();
    _targetWatch?.stop();
    _trials.clear();
    setState(() {
      _practice = false;
      _target = false;
      _feedback = 'Tap only when the circle appears';
    });
    _schedule();
    _phaseTimer = Timer(widget.protocol.scoredDuration, _complete);
  }

  void _schedule() {
    _timer?.cancel();
    final delay =
        widget.protocol.minimumDelay.inMilliseconds +
        _random.nextInt(
          widget.protocol.maximumDelay.inMilliseconds -
              widget.protocol.minimumDelay.inMilliseconds +
              1,
        );
    _plannedDelayMs = delay;
    _targetOnsetMonotonicMs = null;
    _timer = Timer(Duration(milliseconds: delay), () {
      if (!mounted || _finished) return;
      _targetOnsetMonotonicMs = _sessionWatch.elapsedMilliseconds;
      _targetWatch = Stopwatch()..start();
      setState(() {
        _target = true;
        _feedback = 'TAP';
      });
      _timer = Timer(
        widget.protocol.responseTimeout,
        () => _record(_trial(PvtClassification.omission)),
      );
    });
  }

  void _tap() {
    if (_finished) return;
    if (!_target) {
      _record(_trial(PvtClassification.falseStart));
      return;
    }
    final ms = _targetWatch!.elapsedMilliseconds;
    _record(_trial(PvtClassifier.classify(responseMs: ms), responseMs: ms));
  }

  PvtTrial _trial(PvtClassification classification, {int? responseMs}) {
    final timestamp = widget.controller.currentTimestamp;
    return PvtTrial(
      responseMs: responseMs,
      classification: classification,
      delayMs: _plannedDelayMs,
      targetOnsetMonotonicMs: _targetOnsetMonotonicMs,
      sourceTimestamp: timestamp.sourceIso8601,
      utcTimestamp: timestamp.utcTimestamp.toIso8601String(),
      sourceOffsetMinutes: timestamp.sourceOffsetMinutes,
    );
  }

  void _record(PvtTrial trial) {
    _timer?.cancel();
    _targetWatch?.stop();
    if (!_practice) _trials.add(trial);
    if (!mounted) return;
    setState(() {
      _target = false;
      _feedback = trial.responseMs == null
          ? trial.classification.name
          : '${trial.responseMs} ms';
    });
    final feedback = trial.classification == PvtClassification.falseStart
        ? widget.protocol.falseStartFeedback
        : widget.protocol.responseFeedback;
    _timer = Timer(feedback, _schedule);
  }

  Future<void> _complete() async {
    if (_finished || _attemptId == null) return;
    _finished = true;
    _timer?.cancel();
    _phaseTimer?.cancel();
    final result = PvtSessionResult(_trials);
    await widget.controller.completeAssessment(
      TaskKind.pvt,
      widget.period,
      attemptId: _attemptId!,
      payload: <String, Object?>{
        'instrument_version': 'pvt-b-v1',
        'summary_version': 'pvt-summary-v1',
        'lapse_threshold_ms': widget.protocol.lapseThresholdMs,
        'trials': result.trials.map((t) => t.toJson()).toList(),
        'summary': result.summary.toJson(),
      },
    );
    await _restoreOrientation();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _abort(String reason) async {
    _pendingAbortReason ??= reason;
    if (_finished) return;
    _timer?.cancel();
    _phaseTimer?.cancel();
    if (_attemptId == null) {
      await _restoreOrientation();
      return;
    }
    _finished = true;
    await widget.controller.abortAssessment(
      TaskKind.pvt,
      widget.period,
      attemptId: _attemptId!,
      reason: _pendingAbortReason!,
    );
    await _restoreOrientation();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      unawaited(_abort('app_interrupted'));
    }
  }

  Future<void> _restoreOrientation() => widget.lockOrientation
      ? SystemChrome.setPreferredOrientations(DeviceOrientation.values)
      : Future<void>.value();
  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _phaseTimer?.cancel();
    if (!_finished) unawaited(_abort('screen_closed'));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: InkWell(
        onTap: _tap,
        child: SizedBox.expand(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(_practice ? 'Practice · 10 seconds' : 'PVT · 3 minutes'),
              const SizedBox(height: 48),
              AnimatedContainer(
                duration: const Duration(milliseconds: 80),
                width: _target ? 160 : 90,
                height: _target ? 160 : 90,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _target
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.surfaceContainerHighest,
                ),
              ),
              const SizedBox(height: 36),
              Text(_feedback, style: Theme.of(context).textTheme.titleLarge),
            ],
          ),
        ),
      ),
    ),
  );
}
