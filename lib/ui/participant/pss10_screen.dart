import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../study/ema_instrument.dart';
import '../../study/lab_assessment.dart';
import '../../study/pss10_instrument.dart';
import '../common/discrete_response_slider.dart';

final class Pss10Screen extends StatefulWidget {
  const Pss10Screen({
    required this.controller,
    this.onComplete,
    this.previewMode = false,
    super.key,
  });

  final AppController controller;
  final VoidCallback? onComplete;
  final bool previewMode;

  @override
  State<Pss10Screen> createState() => _Pss10ScreenState();
}

final class _Pss10ScreenState extends State<Pss10Screen> {
  static const _scale = ResponseScale(<ResponseOption>[
    ResponseOption(0, 'Never'),
    ResponseOption(1, 'Almost Never'),
    ResponseOption(2, 'Sometimes'),
    ResponseOption(3, 'Fairly Often'),
    ResponseOption(4, 'Very Often'),
  ]);

  late final Map<int, int> _answers = widget.previewMode
      ? <int, int>{}
      : widget.controller.latestLabQuestionnaireDraft(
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
    if (!widget.previewMode) {
      unawaited(
        widget.controller.saveLabQuestionnaireDraft(
          instrument: Pss10Instrument.instrumentVersion,
          phase: LabAssessmentPhase.preExperiment,
          responses: _answers,
        ),
      );
    }
  }

  Future<void> _next() async {
    if (_page < 4) {
      setState(() => _page++);
      return;
    }
    if (widget.previewMode) {
      if (mounted) Navigator.of(context).pop();
    } else {
      await widget.controller.submitLabPss10(Pss10Response(_answers));
      widget.onComplete?.call();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('PSS-10 · Before experiment')),
    body: SafeArea(
      child: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              key: ValueKey<int>(_page),
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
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
                  Text(
                    item.prompt,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 10),
                  DiscreteResponseSlider(
                    key: Key('pss-response-${item.number}'),
                    scale: _scale,
                    value: _answers[item.number],
                    onChanged: (value) => _answer(item, value),
                  ),
                  const SizedBox(height: 22),
                ],
              ],
            ),
          ),
          Container(
            key: const Key('pss-bottom-navigation'),
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              border: Border(
                top: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
            ),
            child: Row(
              children: <Widget>[
                TextButton(
                  onPressed: _page > 0 ? () => setState(() => _page--) : null,
                  child: const Text('Back'),
                ),
                const Spacer(),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                  onPressed: _pageComplete ? _next : null,
                  child: Text(_page == 4 ? 'Submit' : 'Continue'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
