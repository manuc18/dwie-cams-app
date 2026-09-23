import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../app/app_controller.dart';
import '../../study/flanker.dart';
import '../../study/study_models.dart';
import '../../study/task_schedule.dart';

final class FlankerScreen extends StatefulWidget {
  const FlankerScreen({
    required this.controller,
    required this.seed,
    this.protocol = FlankerProtocol.standard,
    this.lockOrientation = true,
    super.key,
  });
  final AppController controller;
  final int seed;
  final FlankerProtocol protocol;
  final bool lockOrientation;
  @override
  State<FlankerScreen> createState() => _FlankerScreenState();
}

final class _FlankerScreenState extends State<FlankerScreen>
    with WidgetsBindingObserver {
  late final FlankerSequences _sequences = FlankerSequences.generate(
    seed: widget.seed,
    practiceCount: widget.protocol.practiceTrials,
    scoredCount: 512,
  );
  final List<FlankerTrial> _trials = <FlankerTrial>[];
  Timer? _timer;
  Timer? _blockTimer;
  Stopwatch? _watch;
  final Stopwatch _sessionWatch = Stopwatch();
  String? _attempt;
  int _practiceIndex = 0, _scoredIndex = 0;
  int? _stimulusOnsetMonotonicMs;
  bool _showStimulus = false, _finished = false;
  bool _trialInProgress = false;
  bool _disposed = false;
  String? _pendingAbortReason;
  String? _practiceFeedback;

  bool get _isPractice => _practiceIndex < widget.protocol.practiceTrials;
  FlankerTrialSpec get _currentSpec => _isPractice
      ? _sequences.practice[_practiceIndex]
      : _sequences.scored[_scoredIndex];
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
      await _restore();
      return;
    }
    final attempt = await widget.controller.startAssessment(
      TaskKind.flanker,
      EmaPeriod.evening,
    );
    _attempt = attempt;
    if (_disposed || _pendingAbortReason != null) {
      await _abort(_pendingAbortReason ?? 'screen_closed');
      return;
    }
    _sessionWatch.start();
    _next();
  }

  void _next() {
    if (_finished) return;
    _stimulusOnsetMonotonicMs = null;
    _trialInProgress = true;
    setState(() => _showStimulus = false);
    _timer = Timer(widget.protocol.fixationDuration, () {
      if (!mounted) return;
      _stimulusOnsetMonotonicMs = _sessionWatch.elapsedMilliseconds;
      _watch = Stopwatch()..start();
      setState(() => _showStimulus = true);
      _timer = Timer(widget.protocol.responseDeadline, () => _record(null));
    });
  }

  void _respond(ArrowDirection response) {
    if (!_showStimulus || _finished) return;
    _record(response);
  }

  void _record(ArrowDirection? response) {
    _timer?.cancel();
    _watch?.stop();
    final spec = _currentSpec;
    final timestamp = widget.controller.currentTimestamp;
    final trial = FlankerTrial(
      condition: spec.condition,
      direction: spec.direction,
      correct: response == spec.direction,
      responseMs: response == null ? null : _watch!.elapsedMilliseconds,
      omitted: response == null,
      stimulusOnsetMonotonicMs: _stimulusOnsetMonotonicMs,
      sourceTimestamp: timestamp.sourceIso8601,
      utcTimestamp: timestamp.utcTimestamp.toIso8601String(),
      sourceOffsetMinutes: timestamp.sourceOffsetMinutes,
    );
    final wasPractice = _isPractice;
    if (wasPractice) {
      _practiceIndex++;
      _practiceFeedback = trial.omitted
          ? 'Too slow'
          : trial.correct
          ? 'Correct'
          : 'Incorrect';
    } else {
      _trials.add(trial);
      _scoredIndex++;
    }
    _trialInProgress = false;
    if (mounted) setState(() => _showStimulus = false);
    final pause = wasPractice
        ? widget.protocol.practiceFeedback
        : widget.protocol.interTrialInterval;
    _timer = Timer(pause, () {
      _practiceFeedback = null;
      if (wasPractice && !_isPractice) {
        _blockTimer = Timer(widget.protocol.scoredDuration, _complete);
      }
      _next();
    });
  }

  Future<void> _complete() async {
    if (_finished || _attempt == null) return;
    _finished = true;
    _timer?.cancel();
    _blockTimer?.cancel();
    final summary = FlankerSummary.fromTrials(
      _trials,
      excludedTrialCount: _trialInProgress ? 1 : 0,
    );
    await widget.controller.completeAssessment(
      TaskKind.flanker,
      EmaPeriod.evening,
      attemptId: _attempt!,
      payload: <String, Object?>{
        'instrument_version': 'flanker-v1',
        'generator_version': 'flanker-sequence-v1',
        'summary_version': 'flanker-summary-v1',
        'seed': widget.seed,
        'trials': _trials.map((t) => t.toJson()).toList(),
        'summary': summary.toJson(),
      },
    );
    await _restore();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _abort([String reason = 'app_interrupted']) async {
    _pendingAbortReason ??= reason;
    if (_finished) return;
    _timer?.cancel();
    _blockTimer?.cancel();
    if (_attempt == null) {
      await _restore();
      return;
    }
    _finished = true;
    await widget.controller.abortAssessment(
      TaskKind.flanker,
      EmaPeriod.evening,
      attemptId: _attempt!,
      reason: _pendingAbortReason!,
    );
    await _restore();
  }

  Future<void> _restore() => widget.lockOrientation
      ? SystemChrome.setPreferredOrientations(DeviceOrientation.values)
      : Future<void>.value();
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      unawaited(_abort('app_interrupted'));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _blockTimer?.cancel();
    if (!_finished) unawaited(_abort('screen_closed'));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spec = _currentSpec;
    final center = spec.direction == ArrowDirection.left ? '←' : '→';
    final flank = spec.condition == FlankerCondition.congruent
        ? center
        : (spec.direction == ArrowDirection.left ? '→' : '←');
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                _isPractice
                    ? 'Practice · focus on the centre arrow'
                    : 'Arrow matching · 3 minutes',
              ),
            ),
            const Spacer(),
            Text(
              _showStimulus ? '$flank $flank $center $flank $flank' : '+',
              key: const Key('flanker-stimulus'),
              style: const TextStyle(fontSize: 52, letterSpacing: 4),
            ),
            if (_practiceFeedback != null)
              Text(
                _practiceFeedback!,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            const Spacer(),
            Row(
              children: <Widget>[
                Expanded(
                  child: SizedBox(
                    height: 96,
                    child: FilledButton(
                      onPressed: () => _respond(ArrowDirection.left),
                      child: const Text('← LEFT'),
                    ),
                  ),
                ),
                Expanded(
                  child: SizedBox(
                    height: 96,
                    child: FilledButton(
                      onPressed: () => _respond(ArrowDirection.right),
                      child: const Text('RIGHT →'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
