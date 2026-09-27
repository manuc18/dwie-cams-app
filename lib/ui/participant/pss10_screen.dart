import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../study/lab_assessment.dart';
import '../../study/pss10_instrument.dart';

final class Pss10Screen extends StatefulWidget {
  const Pss10Screen({required this.controller, this.onComplete, super.key});

  final AppController controller;
  final VoidCallback? onComplete;

  @override
  State<Pss10Screen> createState() => _Pss10ScreenState();
}

final class _Pss10ScreenState extends State<Pss10Screen> {
  late final Map<int, int> _answers = widget.controller
      .latestLabQuestionnaireDraft(
        instrument: Pss10Instrument.instrumentVersion,
        phase: LabAssessmentPhase.preExperiment,
      );
  int _page = 0;

  List<Pss10Item> get _items =>
      Pss10Instrument.items.skip(_page * 2).take(2).toList();
  bool get _pageComplete =>
      _items.every((item) => _answers.containsKey(item.number));

  void _answer(Pss10Item item, int value) {
    setState(() => _answers[item.number] = value);
    unawaited(
      widget.controller.saveLabQuestionnaireDraft(
        instrument: Pss10Instrument.instrumentVersion,
        phase: LabAssessmentPhase.preExperiment,
        responses: _answers,
      ),
    );
  }

  Future<void> _next() async {
    if (_page < 4) {
      setState(() => _page++);
      return;
    }
    await widget.controller.submitLabPss10(Pss10Response(_answers));
    widget.onComplete?.call();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('PSS-10 · Before experiment')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: <Widget>[
          const Text(
            'During the last month, how often have you felt or thought this way?',
          ),
          const SizedBox(height: 16),
          for (final item in _items) ...<Widget>[
            Text(
              'Question ${item.number} of 10',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 6),
            Text(item.prompt, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final option in Pss10Instrument.anchors.entries)
                  ChoiceChip(
                    key: Key(
                      _answers[item.number] == option.key
                          ? 'pss-selected-${item.number}-${option.key}'
                          : 'pss-${item.number}-${option.key}',
                    ),
                    label: Text(option.value),
                    selected: _answers[item.number] == option.key,
                    onSelected: (_) => _answer(item, option.key),
                  ),
              ],
            ),
            const SizedBox(height: 22),
          ],
          Row(
            children: <Widget>[
              if (_page > 0)
                TextButton(
                  onPressed: () => setState(() => _page--),
                  child: const Text('Back'),
                ),
              const Spacer(),
              FilledButton(
                onPressed: _pageComplete ? _next : null,
                child: Text(_page == 4 ? 'Submit' : 'Next'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
