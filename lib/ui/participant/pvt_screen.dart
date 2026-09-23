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
  Stopwatch? _targetWatch;
  String? _attemptId;
  bool _practice = true, _target = false, _finished = false;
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
    _attemptId = await widget.controller.startAssessment(
      TaskKind.pvt,
      widget.period,
    );
    _schedule();
    Timer(widget.protocol.practiceDuration, () {
      if (!mounted) return;
      _trials.clear();
      setState(() => _practice = false);
      Timer(widget.protocol.scoredDuration, _complete);
    });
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
    _timer = Timer(Duration(milliseconds: delay), () {
      if (!mounted || _finished) return;
      _targetWatch = Stopwatch()..start();
      setState(() {
        _target = true;
        _feedback = 'TAP';
      });
      _timer = Timer(
        widget.protocol.responseTimeout,
        () =>
            _record(const PvtTrial(classification: PvtClassification.omission)),
      );
    });
  }

  void _tap() {
    if (_finished) return;
    if (!_target) {
      _record(const PvtTrial(classification: PvtClassification.falseStart));
      return;
    }
    final ms = _targetWatch!.elapsedMilliseconds;
    _record(
      PvtTrial(
        responseMs: ms,
        classification: PvtClassifier.classify(responseMs: ms),
      ),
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
    _timer = Timer(const Duration(milliseconds: 700), _schedule);
  }

  Future<void> _complete() async {
    if (_finished || _attemptId == null) return;
    _finished = true;
    _timer?.cancel();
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
    if (_finished || _attemptId == null) return;
    _finished = true;
    _timer?.cancel();
    await widget.controller.abortAssessment(
      TaskKind.pvt,
      widget.period,
      attemptId: _attemptId!,
      reason: reason,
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
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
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
