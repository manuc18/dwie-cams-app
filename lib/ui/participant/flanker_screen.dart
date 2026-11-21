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
    this.previewMode = false,
    this.monotonicNowMs,
    super.key,
  });

  final AppController controller;
  final int seed;
  final FlankerProtocol protocol;
  final bool lockOrientation;
  final bool previewMode;
  final int Function()? monotonicNowMs;

  @override
  State<FlankerScreen> createState() => _FlankerScreenState();
}

final class _FlankerScreenState extends State<FlankerScreen>
    with WidgetsBindingObserver {
  late final FlankerSequences _sequences = FlankerSequences.generate(
    seed: widget.seed,
    practiceCount: widget.protocol.practiceTrials,
  );
  final List<FlankerTrial> _trials = <FlankerTrial>[];
  final Stopwatch _monotonicWatch = Stopwatch();
  Timer? _timer;
  Timer? _scoredTimer;
  String? _attempt;
  int _practiceIndex = 0;
  int _scoredIndex = 0;
  int? _sessionStartMonotonicMs;
  int? _scoredStartMonotonicMs;
  int? _flankerOnsetMonotonicMs;
  int? _targetOnsetMonotonicMs;
  bool _showFlankers = false;
  bool _showTarget = false;
  bool _showFixation = false;
  bool _finished = false;
  bool _disposed = false;
  bool _started = false, _starting = false, _orientationLocked = false;
  bool _orientationReady = false, _awaitingScoredStart = false;
  bool _timeLimitReached = false;
  String? _pendingAbortReason;
  String? _practiceFeedback;
  String? _failure;

  bool get _isPractice => _practiceIndex < widget.protocol.practiceTrials;
  int get _nowMonotonicMs =>
      widget.monotonicNowMs?.call() ?? _monotonicWatch.elapsedMilliseconds;
  int get _sessionElapsedMs =>
      _nowMonotonicMs - (_sessionStartMonotonicMs ?? _nowMonotonicMs);
  FlankerTrialSpec get _currentSpec {
    if (_isPractice) return _sequences.practice[_practiceIndex];
    return _sequences.scored.trialAt(_scoredIndex);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  Future<void> _start() async {
    if (_started || _starting || _disposed) return;
    setState(() {
      _started = true;
      _starting = true;
    });
    if (widget.lockOrientation) {
      try {
        await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]).timeout(const Duration(seconds: 4));
        _orientationLocked = true;
      } on Exception {
        _orientationLocked = true;
        await _restore();
      }
    }
    if (_disposed || _pendingAbortReason != null) {
      await _restore();
      return;
    }
    if (mounted) {
      setState(() {
        _orientationReady = true;
        _starting = false;
      });
    }
  }

  Future<void> _beginPractice() async {
    if (!_orientationReady || _starting || _attempt != null || _disposed) {
      return;
    }
    setState(() => _starting = true);
    try {
      _attempt = widget.previewMode
          ? 'preview'
          : await widget.controller.startAssessment(
              TaskKind.flanker,
              EmaPeriod.evening,
            );
    } on Object {
      if (mounted) {
        setState(() {
          _starting = false;
          _failure = 'Flanker could not start. Return to Today and try again.';
        });
      }
      await _restore();
      return;
    }
    if (_disposed || _pendingAbortReason != null) {
      await _abort(_pendingAbortReason ?? 'screen_closed');
      return;
    }
    _monotonicWatch.start();
    _sessionStartMonotonicMs = _nowMonotonicMs;
    if (widget.protocol.practiceTrials == 0) {
      setState(() => _awaitingScoredStart = true);
    } else {
      _scheduleTrial(widget.protocol.fixationDuration);
    }
    if (mounted) setState(() => _starting = false);
  }

  void _beginScoredBlock() {
    if (!_awaitingScoredStart || _finished || _attempt == null) return;
    _sessionStartMonotonicMs = _nowMonotonicMs;
    _scoredStartMonotonicMs = _nowMonotonicMs;
    _timeLimitReached = false;
    setState(() {
      _awaitingScoredStart = false;
      _practiceFeedback = null;
    });
    _scheduleTrial(widget.protocol.fixationDuration);
    _scoredTimer = Timer(widget.protocol.scoredDuration, () {
      if (_finished) return;
      _timeLimitReached = true;
      // Finish an already-visible trial, but never start one after the limit.
      if (!_showTarget) unawaited(_complete());
    });
  }

  void _scheduleTrial(Duration neutralDuration) {
    _timer?.cancel();
    if (_finished) return;
    setState(() {
      _showFlankers = false;
      _showTarget = false;
      _showFixation = true;
    });
    _timer = Timer(neutralDuration, _showStimulus);
  }

  void _showStimulus() {
    if (!mounted || _finished) return;
    if (!_isPractice &&
        (_timeLimitReached ||
            _sessionElapsedMs >=
                widget.protocol.scoredDuration.inMilliseconds)) {
      unawaited(_complete());
      return;
    }
    _flankerOnsetMonotonicMs = _sessionElapsedMs;
    _targetOnsetMonotonicMs = _flankerOnsetMonotonicMs;
    setState(() {
      _showFixation = false;
      _showFlankers = true;
      _showTarget = true;
    });
    _timer = Timer(
      widget.protocol.responseDeadline,
      () => _record(
        null,
        responseMs: widget.protocol.responseDeadline.inMilliseconds,
      ),
    );
  }

  void _respond(ArrowDirection response) {
    if (!_showTarget || _finished || _targetOnsetMonotonicMs == null) return;
    final latency = _sessionElapsedMs - _targetOnsetMonotonicMs!;
    if (latency >= widget.protocol.responseDeadline.inMilliseconds) {
      _record(
        null,
        responseMs: widget.protocol.responseDeadline.inMilliseconds,
      );
    } else {
      _record(response, responseMs: latency);
    }
  }

  void _record(ArrowDirection? response, {required int responseMs}) {
    if (!_showTarget || _finished) return;
    _timer?.cancel();
    final spec = _currentSpec;
    final timestamp = widget.controller.currentTimestamp;
    final trial = FlankerTrial(
      trialIndex: _isPractice ? null : _scoredIndex + 1,
      condition: spec.condition,
      direction: spec.direction,
      responseDirection: response,
      correct: response == spec.direction,
      responseMs: responseMs,
      omitted: response == null,
      flankerOnsetMonotonicMs: _flankerOnsetMonotonicMs,
      stimulusOnsetMonotonicMs: _targetOnsetMonotonicMs,
      responseMonotonicMs: _sessionElapsedMs,
      interTrialIntervalMs: widget.protocol.fixationDuration.inMilliseconds,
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
    if (mounted) {
      setState(() {
        _showFlankers = false;
        _showTarget = false;
        _showFixation = true;
      });
    }
    if (!wasPractice && _timeLimitReached) {
      unawaited(_complete());
      return;
    }
    if (!wasPractice) {
      _scheduleTrial(widget.protocol.fixationDuration);
      return;
    }
    _timer = Timer(widget.protocol.practiceFeedback, () {
      _practiceFeedback = null;
      if (!_isPractice) {
        setState(() {
          _awaitingScoredStart = true;
          _showFixation = false;
        });
      } else {
        _scheduleTrial(widget.protocol.fixationDuration);
      }
    });
  }

  Future<void> _complete() async {
    if (_finished || _attempt == null || !mounted) return;
    setState(() => _finished = true);
    _timer?.cancel();
    _scoredTimer?.cancel();
    try {
      await _saveResult();
    } on Object {
      if (mounted) {
        setState(() {
          _failure =
              'Flanker could not save this attempt. Return to Today and check the task status.';
        });
      }
      await _restore();
      return;
    }
    await _restore();
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _saveResult() async {
    final elapsed = Duration(
      milliseconds:
          _nowMonotonicMs - (_scoredStartMonotonicMs ?? _nowMonotonicMs),
    );
    final summary = FlankerSummary.fromTrials(_trials, scoredElapsed: elapsed);
    if (!widget.previewMode) {
      await widget.controller.completeAssessment(
        TaskKind.flanker,
        EmaPeriod.evening,
        attemptId: _attempt!,
        payload: <String, Object?>{
          'instrument_version': 'dwie-arrow-matching-v3',
          'generator_version': 'flanker-sequence-v4',
          'summary_version': 'flanker-summary-v2',
          'seed': widget.seed,
          'fixation_ms': widget.protocol.fixationDuration.inMilliseconds,
          'flanker_lead_ms': 0,
          'response_deadline_ms':
              widget.protocol.responseDeadline.inMilliseconds,
          'scored_duration_target_ms':
              widget.protocol.scoredDuration.inMilliseconds,
          'scored_elapsed_ms': elapsed.inMilliseconds,
          'scored_trial_count': _trials.length,
          'congruent_trial_count': _trials
              .where((trial) => trial.condition == FlankerCondition.congruent)
              .length,
          'incongruent_trial_count': _trials
              .where((trial) => trial.condition == FlankerCondition.incongruent)
              .length,
          'trials': _trials.map((trial) => trial.toJson()).toList(),
          'summary': summary.toJson(),
        },
      );
    }
  }

  Future<void> _abort([String reason = 'app_interrupted']) async {
    if (_finished) return;
    _pendingAbortReason ??= reason;
    _timer?.cancel();
    _scoredTimer?.cancel();
    if (mounted && !_disposed) setState(() {});
    if (_attempt == null) {
      await _restore();
      return;
    }
    _finished = true;
    try {
      if (!widget.previewMode) {
        await widget.controller.abortAssessment(
          TaskKind.flanker,
          EmaPeriod.evening,
          attemptId: _attempt!,
          reason: _pendingAbortReason!,
        );
      }
    } on Object {
      // The study engine recovers a started attempt without a terminal event.
    } finally {
      await _restore();
    }
  }

  Future<void> _restore() async {
    if (!_orientationLocked) return;
    _orientationLocked = false;
    try {
      await SystemChrome.setPreferredOrientations(
        DeviceOrientation.values,
      ).timeout(const Duration(seconds: 4));
    } on Exception {
      // Orientation is best effort and must not block navigation.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final interrupted =
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached;
    if (_started && interrupted) {
      unawaited(_abort('app_interrupted'));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _scoredTimer?.cancel();
    if (_started && !_finished) unawaited(_abort('screen_closed'));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_pendingAbortReason != null || _failure != null) {
      return _transition(
        context,
        title: _failure == null
            ? 'Flanker interrupted'
            : 'Flanker needs attention',
        message: _failure ?? 'Return to Today to start a fresh attempt.',
        buttonLabel: 'Return to Today',
        buttonKey: const Key('flanker-return'),
        onPressed: () => Navigator.of(context).maybePop(),
      );
    }
    if (_finished) {
      return const Scaffold(body: Center(child: Text('Saving Flanker…')));
    }
    if (!_started) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      'Arrow matching instructions',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Focus on the centre arrow and ignore the arrows beside it.\n\n'
                      'Press LEFT when the centre arrow points left and RIGHT when it points right. '
                      'All five arrows appear together after a +. Respond before they disappear. '
                      'The scored task lasts 3 minutes.',
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      key: const Key('flanker-start-practice'),
                      onPressed: _start,
                      child: const Text('Start practice'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    if (!_orientationReady || _attempt == null) {
      return _transition(
        context,
        title: 'Landscape mode',
        message: 'Hold your phone steady and focus on the centre arrow.',
        buttonLabel: 'Begin practice',
        buttonKey: const Key('flanker-begin-practice'),
        onPressed: _starting ? null : _beginPractice,
      );
    }
    if (_awaitingScoredStart) {
      return _transition(
        context,
        title: 'Practice complete',
        message: 'The task is ready. Respond quickly and accurately.',
        buttonLabel: 'Start task',
        buttonKey: const Key('flanker-start-task'),
        onPressed: _beginScoredBlock,
      );
    }
    final spec = _currentSpec;
    final flankDirection = spec.condition == FlankerCondition.congruent
        ? spec.direction
        : spec.direction == ArrowDirection.left
        ? ArrowDirection.right
        : ArrowDirection.left;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Column(
            children: <Widget>[
              Text(
                _isPractice
                    ? 'Practice ${_practiceIndex + 1} of ${widget.protocol.practiceTrials} · '
                          'focus on the centre arrow'
                    : 'Flanker · 3 minutes',
                textAlign: TextAlign.center,
              ),
              const Spacer(),
              SizedBox(
                height: 48,
                child: _showFixation
                    ? const Center(
                        child: Text(
                          '+',
                          key: Key('flanker-fixation'),
                          style: TextStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          for (var index = 0; index < 5; index++)
                            SizedBox(
                              key: Key('flanker-arrow-cell-$index'),
                              width: 48,
                              height: 48,
                              child: _arrowFor(
                                index,
                                spec.direction,
                                flankDirection,
                              ),
                            ),
                        ],
                      ),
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
                      height: 72,
                      child: FilledButton.icon(
                        key: const Key('flanker-left-response'),
                        onPressed: () => _respond(ArrowDirection.left),
                        icon: const Icon(Icons.arrow_back),
                        label: const Text('LEFT'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: SizedBox(
                      height: 72,
                      child: FilledButton.icon(
                        key: const Key('flanker-right-response'),
                        onPressed: () => _respond(ArrowDirection.right),
                        icon: const Icon(Icons.arrow_forward),
                        label: const Text('RIGHT'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _transition(
    BuildContext context, {
    required String title,
    required String message,
    required String buttonLabel,
    required Key buttonKey,
    required VoidCallback? onPressed,
  }) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(title, style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 12),
                Text(message),
                const SizedBox(height: 24),
                FilledButton(
                  key: buttonKey,
                  onPressed: onPressed,
                  child: Text(buttonLabel),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget? _arrowFor(int index, ArrowDirection target, ArrowDirection flank) {
    final isCentre = index == 2;
    if (isCentre && !_showTarget) return null;
    if (!isCentre && !_showFlankers) return null;
    return CustomPaint(
      key: Key(isCentre ? 'flanker-centre-arrow' : 'flanker-arrow-$index'),
      painter: _ArrowPainter(isCentre ? target : flank),
    );
  }
}

final class _ArrowPainter extends CustomPainter {
  const _ArrowPainter(this.direction);

  final ArrowDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF102A43)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final left = direction == ArrowDirection.left;
    final startX = left ? size.width * 0.78 : size.width * 0.22;
    final endX = left ? size.width * 0.22 : size.width * 0.78;
    final centreY = size.height / 2;
    canvas.drawLine(Offset(startX, centreY), Offset(endX, centreY), paint);
    final headX = left ? size.width * 0.42 : size.width * 0.58;
    canvas.drawLine(
      Offset(endX, centreY),
      Offset(headX, size.height * 0.28),
      paint,
    );
    canvas.drawLine(
      Offset(endX, centreY),
      Offset(headX, size.height * 0.72),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _ArrowPainter oldDelegate) =>
      oldDelegate.direction != direction;
}
