import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../study/study_models.dart';

final class EmaScreen extends StatefulWidget {
  const EmaScreen({required this.controller, required this.period, super.key});

  final AppController controller;
  final EmaPeriod period;

  @override
  State<EmaScreen> createState() => _EmaScreenState();
}

final class _EmaScreenState extends State<EmaScreen> {
  var _step = 0;
  final List<int?> _answers = <int?>[null, null, null, null];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('${_periodName(widget.period)} check-in')),
    body: SafeArea(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        child: _step < 4 ? _question(context) : _review(context),
      ),
    ),
  );

  Widget _question(BuildContext context) {
    final prompts = <String>[
      'How fatigued do you feel?',
      'How stressed do you feel?',
      'How high is your workload?',
      'How was your sleep quality?',
    ];
    return Padding(
      key: ValueKey<int>(_step),
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'Question ${_step + 1} of 4',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 12),
          Text(
            prompts[_step],
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          const Text('Choose from 0 (lowest) to 10 (highest).'),
          const SizedBox(height: 24),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (var value = 0; value <= 10; value++)
                ChoiceChip(
                  label: Text('$value'),
                  selected: _answers[_step] == value,
                  onSelected: (_) => setState(() => _answers[_step] = value),
                ),
            ],
          ),
          if (_step == 3 && widget.period == EmaPeriod.evening) ...<Widget>[
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => setState(() => _answers[_step] = -1),
              child: const Text('Not applicable'),
            ),
          ],
          const Spacer(),
          FilledButton(
            onPressed: _answers[_step] == null
                ? null
                : () => setState(() => _step += 1),
            child: Text(_step == 3 ? 'Review answers' : 'Next'),
          ),
        ],
      ),
    );
  }

  Widget _review(BuildContext context) {
    final sleepNotApplicable = _answers[3] == -1;
    return ListView(
      key: const ValueKey<String>('review'),
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
      children: <Widget>[
        Text(
          'Review your answers',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 16),
        Text('Fatigue: ${_answers[0]}'),
        Text('Stress: ${_answers[1]}'),
        Text('Workload: ${_answers[2]}'),
        Text(
          'Sleep quality: ${sleepNotApplicable ? 'Not applicable' : _answers[3]}',
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: widget.controller.isBusy
              ? null
              : () async {
                  await widget.controller.submitEma(
                    EmaResponse(
                      period: widget.period,
                      fatigue: _answers[0]!,
                      stress: _answers[1]!,
                      workload: _answers[2]!,
                      sleepQuality: sleepNotApplicable ? null : _answers[3],
                      sleepNotApplicable: sleepNotApplicable,
                    ),
                  );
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
}

String _periodName(EmaPeriod period) =>
    period == EmaPeriod.morning ? 'Morning' : 'Evening';
