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
    this.previewMode = false,
    super.key,
  });

  final AppController controller;
  final LabAssessmentPhase phase;
  final VoidCallback? onComplete;
  final bool previewMode;

  @override
  State<VasFScreen> createState() => _VasFScreenState();
}

final class _VasFScreenState extends State<VasFScreen> {
  late final Map<int, int> _answers = widget.previewMode
      ? <int, int>{}
      : widget.controller.latestLabQuestionnaireDraft(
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
    if (!widget.previewMode) {
      unawaited(
        widget.controller.saveLabQuestionnaireDraft(
          instrument: VasFInstrument.instrumentVersion,
          phase: widget.phase,
          responses: _answers,
        ),
      );
    }
  }

  Future<void> _next() async {
    if (_page < 8) {
      setState(() => _page++);
      return;
    }
    if (widget.previewMode) {
      if (mounted) Navigator.of(context).pop();
    } else {
      await widget.controller.submitLabVasF(
        VasFResponse(phase: widget.phase, responses: _answers),
      );
      widget.onComplete?.call();
    }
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
      child: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              key: ValueKey<int>(_page),
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              children: <Widget>[
                const Text(
                  'Tap or drag each slider to show how you feel right now.',
                ),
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
              ],
            ),
          ),
          Container(
            key: const Key('vas-bottom-navigation'),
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
                  child: Text(_page == 8 ? 'Submit' : 'Continue'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
