import 'dart:async';
import 'package:flutter/material.dart';
import '../../app/app_controller.dart';
import '../../study/cbi_s_instrument.dart';
import '../../study/study_models.dart';
import '../../study/task_schedule.dart';
import '../common/discrete_response_slider.dart';

final class CbiSScreen extends StatefulWidget {
  const CbiSScreen({
    required this.controller,
    this.startAttempt = true,
    super.key,
  });
  final AppController controller;
  final bool startAttempt;
  @override
  State<CbiSScreen> createState() => _CbiSScreenState();
}

final class _CbiSScreenState extends State<CbiSScreen> {
  final Map<int, int> _answers = <int, int>{};
  var _index = 0;
  String? _attemptId;
  bool _finished = false;
  @override
  void initState() {
    super.initState();
    _answers.addAll(widget.controller.latestCbiSDraft());
    final missing = CbiSInstrument.questions.indexWhere(
      (q) => !_answers.containsKey(q.number),
    );
    _index = missing < 0 ? 24 : missing;
    if (widget.startAttempt) unawaited(_startAttempt());
  }

  Future<void> _startAttempt() async {
    _attemptId = await widget.controller.startAssessment(
      TaskKind.cbiS,
      EmaPeriod.evening,
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final question = CbiSInstrument.questions[_index];
    return Scaffold(
      appBar: AppBar(title: const Text('Student well-being check')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: <Widget>[
            Text(
              _heading(question.domain),
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Text('Question ${_index + 1} of 25'),
            const SizedBox(height: 16),
            Text(
              question.prompt,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 24),
            DiscreteResponseSlider(
              scale: CbiSInstrument.scale,
              value: _answers[question.number],
              onChanged: (value) {
                setState(() => _answers[question.number] = value);
                unawaited(
                  widget.controller.saveCbiSDraft(
                    _answers,
                    attemptId: _attemptId,
                  ),
                );
              },
            ),
            const SizedBox(height: 28),
            FilledButton(
              onPressed: _answers[question.number] == null || _attemptId == null
                  ? null
                  : () async {
                      if (_index < 24) {
                        setState(() => _index += 1);
                      } else {
                        await widget.controller.submitCbiS(
                          CbiSResponse(_answers),
                          attemptId: _attemptId,
                        );
                        _finished = true;
                        if (context.mounted) Navigator.of(context).pop();
                      }
                    },
              child: Text(_index == 24 ? 'Submit' : 'Next'),
            ),
            if (_index > 0)
              TextButton(
                onPressed: () => setState(() => _index -= 1),
                child: const Text('Back'),
              ),
          ],
        ),
      ),
    );
  }

  String _heading(CbiSDomain domain) => switch (domain) {
    CbiSDomain.personal => 'Personal exhaustion',
    CbiSDomain.study => 'Studies',
    CbiSDomain.colleagues => 'Colleagues',
    CbiSDomain.teachers => 'Teachers',
  };

  @override
  void dispose() {
    final attemptId = _attemptId;
    if (!_finished && attemptId != null) {
      unawaited(
        widget.controller.abortAssessment(
          TaskKind.cbiS,
          EmaPeriod.evening,
          attemptId: attemptId,
          reason: 'screen_closed',
        ),
      );
    }
    super.dispose();
  }
}
