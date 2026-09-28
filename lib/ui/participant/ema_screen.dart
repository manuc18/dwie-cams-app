import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../study/ema_instrument.dart';
import '../../study/study_models.dart';
import '../../study/task_schedule.dart';
import '../common/discrete_response_slider.dart';

final class EmaScreen extends StatefulWidget {
  const EmaScreen({
    required this.controller,
    required this.period,
    this.startAttempt = true,
    this.previewMode = false,
    super.key,
  });

  final AppController controller;
  final EmaPeriod period;
  final bool startAttempt;
  final bool previewMode;

  @override
  State<EmaScreen> createState() => _EmaScreenState();
}

final class _EmaScreenState extends State<EmaScreen> {
  var _step = 0;
  final Map<String, int> _answers = <String, int>{};
  String? _attemptId;
  bool _finished = false;

  EmaInstrument get _instrument => EmaInstrument.forPeriod(widget.period);

  @override
  void initState() {
    super.initState();
    if (!widget.previewMode) {
      _answers.addAll(widget.controller.latestEmaDraft(widget.period));
    }
    final unanswered = _instrument.questions.indexWhere(
      (question) => !_answers.containsKey(question.id),
    );
    _step = unanswered < 0 ? _instrument.questions.length : unanswered;
    if (widget.startAttempt && !widget.previewMode) unawaited(_startAttempt());
  }

  Future<void> _startAttempt() async {
    _attemptId = await widget.controller.startAssessment(
      TaskKind.ema,
      widget.period,
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('${_periodName(widget.period)} check-in')),
    body: SafeArea(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        child: _step < _instrument.questions.length
            ? _question(context)
            : _review(context),
      ),
    ),
  );

  Widget _question(BuildContext context) {
    final question = _instrument.questions[_step];
    return ListView(
      key: ValueKey<int>(_step),
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
      children: <Widget>[
        Text(
          'Question ${_step + 1} of ${_instrument.questions.length}',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: 12),
        Text(question.prompt, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        const SizedBox(height: 28),
        DiscreteResponseSlider(
          scale: question.scale,
          value: _answers[question.id],
          onChanged: (value) {
            setState(() => _answers[question.id] = value);
            if (!widget.previewMode) {
              unawaited(
                widget.controller.saveEmaDraft(
                  widget.period,
                  _answers,
                  attemptId: _attemptId,
                ),
              );
            }
          },
        ),
        const SizedBox(height: 40),
        FilledButton(
          onPressed: _answers[question.id] == null
              ? null
              : () => setState(() => _step += 1),
          child: Text(
            _step == _instrument.questions.length - 1
                ? 'Review answers'
                : 'Next',
          ),
        ),
        if (_step > 0)
          TextButton(
            onPressed: () => setState(() => _step -= 1),
            child: const Text('Back'),
          ),
      ],
    );
  }

  Widget _review(BuildContext context) {
    return ListView(
      key: const ValueKey<String>('review'),
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
      children: <Widget>[
        Text(
          'Review your answers',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 16),
        for (final question in _instrument.questions)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(question.prompt),
            trailing: Text(
              '${_answers[question.id]}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed:
              widget.controller.isBusy ||
                  (!widget.previewMode && _attemptId == null)
              ? null
              : () async {
                  if (!widget.previewMode) {
                    await widget.controller.submitEma(
                      EmaResponse(period: widget.period, scores: _answers),
                      attemptId: _attemptId,
                    );
                  }
                  _finished = true;
                  if (context.mounted) {
                    Navigator.of(context).pop();
                  }
                },
          child: const Text('Submit check-in'),
        ),
        TextButton(
          onPressed: () => setState(() => _step = 0),
          child: const Text('Change answers'),
        ),
      ],
    );
  }

  @override
  void dispose() {
    final attemptId = _attemptId;
    if (!_finished && attemptId != null) {
      unawaited(
        widget.controller.abortAssessment(
          TaskKind.ema,
          widget.period,
          attemptId: attemptId,
          reason: 'screen_closed',
        ),
      );
    }
    super.dispose();
  }
}

String _periodName(EmaPeriod period) =>
    period == EmaPeriod.morning ? 'Morning' : 'Evening';
