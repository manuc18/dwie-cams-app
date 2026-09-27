import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../study/lab_assessment.dart';
import '../../study/vas_f_instrument.dart';
import '../common/continuous_vas_slider.dart';

final class VasFScreen extends StatefulWidget {
  const VasFScreen({
    required this.controller,
    required this.phase,
    this.onComplete,
    super.key,
  });

  final AppController controller;
  final LabAssessmentPhase phase;
  final VoidCallback? onComplete;

  @override
  State<VasFScreen> createState() => _VasFScreenState();
}

final class _VasFScreenState extends State<VasFScreen> {
  late final Map<int, int> _answers = widget.controller
      .latestLabQuestionnaireDraft(
        instrument: VasFInstrument.instrumentVersion,
        phase: widget.phase,
      );
  int _page = 0;

  List<VasFItem> get _items =>
      VasFInstrument.items.skip(_page * 2).take(2).toList();
  bool get _pageComplete =>
      _items.every((item) => _answers.containsKey(item.number));

  void _answer(VasFItem item, int value) {
    setState(() => _answers[item.number] = value);
    unawaited(
      widget.controller.saveLabQuestionnaireDraft(
        instrument: VasFInstrument.instrumentVersion,
        phase: widget.phase,
        responses: _answers,
      ),
    );
  }

  Future<void> _next() async {
    if (_page < 8) {
      setState(() => _page++);
      return;
    }
    await widget.controller.submitLabVasF(
      VasFResponse(phase: widget.phase, responses: _answers),
    );
    widget.onComplete?.call();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.phase == LabAssessmentPhase.preExperiment
            ? 'VAS-F · Before experiment'
            : 'VAS-F · After experiment',
      ),
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: <Widget>[
          const Text('Tap or drag each line to show how you feel right now.'),
          const SizedBox(height: 16),
          for (final item in _items) ...<Widget>[
            Text(
              'Item ${item.number} of 18',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            ContinuousVasSlider(
              key: Key('vas-control-${item.number}'),
              markerKey: Key('vas-marker-${item.number}'),
              leftAnchor: item.leftAnchor,
              rightAnchor: item.rightAnchor,
              value: _answers[item.number],
              onChanged: (value) => _answer(item, value),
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
                child: Text(_page == 8 ? 'Submit' : 'Next'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
