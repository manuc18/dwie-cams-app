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
    this.previewMode = false,
    this.monotonicNowMs,
    super.key,
  });
  final AppController controller;
  final EmaPeriod period;
  final PvtProtocol protocol;
  final bool lockOrientation;
  final bool previewMode;
  final int Function()? monotonicNowMs;
  @override
  State<PvtScreen> createState() => _PvtScreenState();
}

final class _PvtScreenState extends State<PvtScreen>
    with WidgetsBindingObserver {
  final _random = Random();
  final _trials = <PvtTrial>[];
  Timer? _transitionTimer;
  Timer? _phaseTimer;
  Timer? _counterTimer;
  final Stopwatch _monotonicWatch = Stopwatch();
  String? _attemptId;
  int? _plannedDelayMs;
  int? _targetOnsetMonotonicMs;
  int? _sessionStartMonotonicMs;
  bool _practice = true, _target = false, _finished = false;
  bool _practiceComplete = false;
  bool _trialInProgress = false, _scoredExpired = false;
  bool _disposed = false;
  bool _started = false, _starting = false, _orientationLocked = false;
  String? _pendingAbortReason;
  String? _panelText;
  Map<String, Object?>? _presentation;
  String _feedback = 'Press only when the counter appears';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  int get _nowMonotonicMs =>
      widget.monotonicNowMs?.call() ?? _monotonicWatch.elapsedMilliseconds;

  int get _sessionElapsedMs =>
      _nowMonotonicMs - (_sessionStartMonotonicMs ?? _nowMonotonicMs);

  Future<void> _start() async {
    if (_started || _starting || _disposed) return;
    setState(() {
      _started = true;
      _starting = true;
    });
    _monotonicWatch.start();
    if (widget.lockOrientation) {
      await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
        DeviceOrientation.portraitUp,
      ]);
      _orientationLocked = true;
    }
    if (_disposed || _pendingAbortReason != null) {
      await _restoreOrientation();
      return;
    }
    final attemptId = widget.previewMode
        ? 'preview'
        : await widget.controller.startAssessment(TaskKind.pvt, widget.period);
    _attemptId = attemptId;
    if (_disposed || _pendingAbortReason != null) {
      await _abort(_pendingAbortReason ?? 'screen_closed');
      return;
    }
    _sessionStartMonotonicMs = _nowMonotonicMs;
    _schedule();
    _phaseTimer = Timer(widget.protocol.practiceDuration, _endPractice);
    if (mounted) setState(() => _starting = false);
  }

  void _endPractice() {
    if (!mounted || _finished) return;
    _transitionTimer?.cancel();
    _counterTimer?.cancel();
    setState(() {
      _practiceComplete = true;
      _target = false;
      _trialInProgress = false;
      _panelText = null;
    });
  }

  void _beginScoredBlock() {
    if (!mounted || _finished || !_practiceComplete) return;
    _trials.clear();
    _sessionStartMonotonicMs = _nowMonotonicMs;
    setState(() {
      _practiceComplete = false;
      _practice = false;
      _target = false;
      _trialInProgress = false;
      _scoredExpired = false;
      _panelText = null;
      _feedback = 'Press only when the counter appears';
    });
    _schedule();
    _phaseTimer = Timer(widget.protocol.scoredDuration, _expireScoredBlock);
  }

  void _expireScoredBlock() {
    if (_finished) return;
    _scoredExpired = true;
    if (!_trialInProgress) unawaited(_complete());
  }

  void _schedule() {
    _transitionTimer?.cancel();
    _counterTimer?.cancel();
    if (_finished || _practiceComplete) return;
    if (!_practice && _scoredExpired) {
      unawaited(_complete());
      return;
    }
    final delay =
        widget.protocol.minimumDelay.inMilliseconds +
        _random.nextInt(
          widget.protocol.maximumDelay.inMilliseconds -
              widget.protocol.minimumDelay.inMilliseconds +
              1,
        );
    _plannedDelayMs = delay;
    _targetOnsetMonotonicMs = null;
    _trialInProgress = true;
    if (mounted) {
      setState(() {
        _target = false;
        _panelText = null;
        _feedback = 'Wait for the counter';
      });
    }
    _transitionTimer = Timer(Duration(milliseconds: delay), () {
      if (!mounted || _finished) return;
      _targetOnsetMonotonicMs = _sessionElapsedMs;
      setState(() {
        _target = true;
        _panelText = '000';
        _feedback = 'Press now';
      });
      _counterTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
        if (!mounted || !_target || _finished) return;
        setState(() {
          _panelText = (_sessionElapsedMs - _targetOnsetMonotonicMs!)
              .toString()
              .padLeft(3, '0');
        });
      });
      _transitionTimer = Timer(
        widget.protocol.responseTimeout,
        () => _record(
          _trial(
            PvtClassification.omission,
            responseMs: widget.protocol.responseTimeout.inMilliseconds,
          ),
        ),
      );
    });
  }

  void _tap() {
    if (_finished || _practiceComplete) return;
    if (!_target) {
      _record(_trial(PvtClassification.falseStart));
      return;
    }
    final ms = _sessionElapsedMs - _targetOnsetMonotonicMs!;
    _record(_trial(PvtClassifier.classify(responseMs: ms), responseMs: ms));
  }

  PvtTrial _trial(PvtClassification classification, {int? responseMs}) {
    final timestamp = widget.controller.currentTimestamp;
    return PvtTrial(
      trialIndex: _practice ? null : _trials.length + 1,
      responseMs: responseMs,
      classification: classification,
      delayMs: _plannedDelayMs,
      targetOnsetMonotonicMs: _targetOnsetMonotonicMs,
      responseMonotonicMs: _sessionElapsedMs,
      sourceTimestamp: timestamp.sourceIso8601,
      utcTimestamp: timestamp.utcTimestamp.toIso8601String(),
      sourceOffsetMinutes: timestamp.sourceOffsetMinutes,
    );
  }

  void _record(PvtTrial trial) {
    _transitionTimer?.cancel();
    _counterTimer?.cancel();
    if (!_practice) _trials.add(trial);
    _trialInProgress = false;
    if (!mounted) return;
    setState(() {
      _target = false;
      _panelText = trial.responseMs?.toString();
      _feedback = trial.responseMs == null
          ? trial.classification.name
          : '${trial.responseMs} ms';
    });
    final feedback = trial.classification == PvtClassification.falseStart
        ? widget.protocol.falseStartFeedback
        : widget.protocol.responseFeedback;
    _transitionTimer = Timer(feedback, _schedule);
  }

  Future<void> _complete() async {
    if (_finished || _attemptId == null) return;
    _finished = true;
    _transitionTimer?.cancel();
    _phaseTimer?.cancel();
    _counterTimer?.cancel();
    final result = PvtSessionResult(_trials);
    if (!widget.previewMode) {
      await widget.controller.completeAssessment(
        TaskKind.pvt,
        widget.period,
        attemptId: _attemptId!,
        payload: <String, Object?>{
          'instrument_version': 'pvt-b-v1',
          'summary_version': 'pvt-summary-v1',
          'minimum_valid_response_ms': widget.protocol.minimumValidResponseMs,
          'lapse_threshold_ms': widget.protocol.lapseThresholdMs,
          'response_timeout_ms': widget.protocol.responseTimeout.inMilliseconds,
          'response_feedback_ms':
              widget.protocol.responseFeedback.inMilliseconds,
          'blank_delay_min_ms': widget.protocol.minimumDelay.inMilliseconds,
          'blank_delay_max_ms': widget.protocol.maximumDelay.inMilliseconds,
          'presentation': _presentation,
          'trials': result.trials.map((t) => t.toJson()).toList(),
          'summary': result.summary.toJson(),
        },
      );
    }
    await _restoreOrientation();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _abort(String reason) async {
    _pendingAbortReason ??= reason;
    if (_finished) return;
    _transitionTimer?.cancel();
    _phaseTimer?.cancel();
    _counterTimer?.cancel();
    if (_attemptId == null) {
      await _restoreOrientation();
      return;
    }
    _finished = true;
    if (!widget.previewMode) {
      await widget.controller.abortAssessment(
        TaskKind.pvt,
        widget.period,
        attemptId: _attemptId!,
        reason: _pendingAbortReason!,
      );
    }
    await _restoreOrientation();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_started && state != AppLifecycleState.resumed) {
      unawaited(_abort('app_interrupted'));
    }
  }

  Future<void> _restoreOrientation() => _orientationLocked
      ? SystemChrome.setPreferredOrientations(DeviceOrientation.values)
      : Future<void>.value();
  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _transitionTimer?.cancel();
    _phaseTimer?.cancel();
    _counterTimer?.cancel();
    if (_started && !_finished) unawaited(_abort('screen_closed'));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: !_started
          ? _instructions(context)
          : _practiceComplete
          ? _readyForScoredTask(context)
          : _task(context),
    ),
  );

  Widget _readyForScoredTask(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Practice complete',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 12),
            const Text('The 3-minute task will start when you are ready.'),
            const SizedBox(height: 24),
            FilledButton(
              key: const Key('pvt-start-task'),
              onPressed: _beginScoredBlock,
              child: const Text('Start task'),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _instructions(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'PVT-B instructions',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 16),
            const Text(
              'This task measures how quickly you respond to a visual signal.',
            ),
            const SizedBox(height: 16),
            const Text(
              '• Keep your eyes on the centre box.\n'
              '• Press only when yellow numbers appear.\n'
              '• Respond as quickly as you can without pressing early.\n'
              '• You will complete a 10-second practice before the 3-minute task.',
            ),
            const SizedBox(height: 24),
            FilledButton(
              key: const Key('pvt-start-practice'),
              onPressed: _start,
              child: const Text('Start practice'),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _task(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final panelWidth = min(240.0, constraints.maxWidth * 0.70);
      final responseSize = (constraints.maxWidth * 0.30).clamp(96.0, 120.0);
      // Capture the actual post-orientation layout, not the pre-lock viewport.
      _presentation = <String, Object?>{
        'version': 'dwie-pvtb-mobile-v2',
        'viewport_width_dp': MediaQuery.sizeOf(context).width,
        'viewport_height_dp': MediaQuery.sizeOf(context).height,
        'device_pixel_ratio': MediaQuery.devicePixelRatioOf(context),
        'task_width_dp': constraints.maxWidth,
        'task_height_dp': constraints.maxHeight,
        'stimulus_panel_width_dp': panelWidth,
        'stimulus_panel_height_dp': 140,
        'stimulus_border_width_dp': 4,
        'stimulus_border_color': '#8B0000',
        'stimulus_background_color': '#000000',
        'counter_color': '#FFEB3B',
        'counter_font_size_dp': 48,
        'response_target_size_dp': responseSize,
        'panel_to_response_gap_dp': 32,
        'group_vertical_offset_dp': -24,
      };
      return SizedBox(
        width: constraints.maxWidth,
        height: constraints.maxHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Center(
            child: Transform.translate(
              offset: const Offset(0, -24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Text(
                    _practice ? 'Practice · 10 seconds' : 'PVT-B · 3 minutes',
                  ),
                  const SizedBox(height: 36),
                  Container(
                    key: const Key('pvt-stimulus-panel'),
                    width: panelWidth,
                    height: 140,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.black,
                      border: Border.all(
                        color: const Color(0xFF8B0000),
                        width: 4,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: _panelText == null
                        ? null
                        : Text(
                            _panelText!,
                            key: const Key('pvt-counter'),
                            style: const TextStyle(
                              color: Color(0xFFFFEB3B),
                              fontFamily: 'monospace',
                              fontSize: 48,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                  const SizedBox(height: 32),
                  SizedBox(
                    key: const Key('pvt-response-area'),
                    width: responseSize,
                    height: responseSize,
                    child: FilledButton(
                      key: const Key('pvt-response-button'),
                      onPressed: _starting ? null : _tap,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF087F78),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        textStyle: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      child: const Text('PRESS', maxLines: 1, softWrap: false),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    _feedback,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
