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
    scoredCount: widget.protocol.scoredTrialCount,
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
  String? _pendingAbortReason;
  String? _practiceFeedback;

  bool get _isPractice => _practiceIndex < widget.protocol.practiceTrials;
  int get _nowMonotonicMs =>
      widget.monotonicNowMs?.call() ?? _monotonicWatch.elapsedMilliseconds;
  int get _sessionElapsedMs =>
      _nowMonotonicMs - (_sessionStartMonotonicMs ?? _nowMonotonicMs);
  FlankerTrialSpec get _currentSpec {
    if (_isPractice) return _sequences.practice[_practiceIndex];
    final index = _scoredIndex >= _sequences.scored.length
        ? _sequences.scored.length - 1
        : _scoredIndex;
    return _sequences.scored[index];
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
      await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      _orientationLocked = true;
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
    _attempt = widget.previewMode
        ? 'preview'
        : await widget.controller.startAssessment(
            TaskKind.flanker,
            EmaPeriod.evening,
          );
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
    _scoredStartMonotonicMs = 0;
    setState(() {
      _awaitingScoredStart = false;
      _practiceFeedback = null;
    });
    _scheduleTrial(widget.protocol.fixationDuration);
    _scoredTimer = Timer(widget.protocol.scoredDuration, () {
      if (!_finished) unawaited(_complete());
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
    _timer = Timer(neutralDuration, _showFlankerStage);
  }

  void _showFlankerStage() {
    if (!mounted || _finished) return;
    _flankerOnsetMonotonicMs = _sessionElapsedMs;
    setState(() {
      _showFixation = false;
      _showFlankers = true;
    });
    _timer = Timer(widget.protocol.flankerLeadDuration, _showTargetStage);
  }

  void _showTargetStage() {
    if (!mounted || _finished) return;
    _targetOnsetMonotonicMs = _sessionElapsedMs;
    setState(() => _showTarget = true);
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
    _record(response, responseMs: _sessionElapsedMs - _targetOnsetMonotonicMs!);
  }

  void _record(ArrowDirection? response, {required int responseMs}) {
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
      interTrialIntervalMs: spec.interTrialInterval.inMilliseconds,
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
    final isFinalScoredTrial =
        !wasPractice && _scoredIndex >= widget.protocol.scoredTrialCount;
    if (mounted && !isFinalScoredTrial) {
      setState(() {
        _showFlankers = false;
        _showTarget = false;
        _showFixation = true;
      });
    }
    if (isFinalScoredTrial) {
      _showFlankers = false;
      _showTarget = false;
      unawaited(_complete());
      return;
    }
    final pause = wasPractice
        ? widget.protocol.practiceFeedback
        : spec.interTrialInterval;
    _timer = Timer(pause, () {
      _practiceFeedback = null;
      if (wasPractice && !_isPractice) {
        setState(() {
          _awaitingScoredStart = true;
          _showFixation = false;
        });
      } else {
        _showFlankerStage();
      }
    });
  }

  Future<void> _complete() async {
    if (_finished || _attempt == null) return;
    _finished = true;
    _timer?.cancel();
    _scoredTimer?.cancel();
    final elapsed = Duration(
      milliseconds: _sessionElapsedMs - (_scoredStartMonotonicMs ?? 0),
    );
    final summary = FlankerSummary.fromTrials(_trials, scoredElapsed: elapsed);
    if (!widget.previewMode) {
      await widget.controller.completeAssessment(
        TaskKind.flanker,
        EmaPeriod.evening,
        attemptId: _attempt!,
        payload: <String, Object?>{
          'instrument_version': 'dwie-arrow-matching-v2',
          'generator_version': 'flanker-sequence-v3',
          'summary_version': 'flanker-summary-v2',
          'seed': widget.seed,
          'flanker_lead_ms': widget.protocol.flankerLeadDuration.inMilliseconds,
          'response_deadline_ms':
              widget.protocol.responseDeadline.inMilliseconds,
          'scored_trial_count': widget.protocol.scoredTrialCount,
          'trials': _trials.map((trial) => trial.toJson()).toList(),
          'summary': summary.toJson(),
        },
      );
    }
    await _restore();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _abort([String reason = 'app_interrupted']) async {
    _pendingAbortReason ??= reason;
    if (_finished) return;
    _timer?.cancel();
    _scoredTimer?.cancel();
    if (_attempt == null) {
      await _restore();
      return;
    }
    _finished = true;
    if (!widget.previewMode) {
      await widget.controller.abortAssessment(
        TaskKind.flanker,
        EmaPeriod.evening,
        attemptId: _attempt!,
        reason: _pendingAbortReason!,
      );
    }
    await _restore();
  }

  Future<void> _restore() => _orientationLocked
      ? SystemChrome.setPreferredOrientations(DeviceOrientation.values)
      : Future<void>.value();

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
                      'A + appears between trials. Respond quickly and accurately.',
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
                    : 'Arrow matching · ${_scoredIndex + 1} of ${widget.protocol.scoredTrialCount}',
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
