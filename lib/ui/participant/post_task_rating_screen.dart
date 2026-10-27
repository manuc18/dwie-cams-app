import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../study/lab_assessment.dart';
import '../../study/post_task_rating_instrument.dart';
import '../../study/ema_instrument.dart';
import '../common/discrete_response_slider.dart';

final class PostTaskRatingScreen extends StatefulWidget {
  const PostTaskRatingScreen({
    required this.controller,
    this.onComplete,
    this.previewMode = false,
    super.key,
  });

  final AppController controller;
  final VoidCallback? onComplete;
  final bool previewMode;

  @override
  State<PostTaskRatingScreen> createState() => _PostTaskRatingScreenState();
}

final class _PostTaskRatingScreenState extends State<PostTaskRatingScreen> {
  static const _scale = ResponseScale(<ResponseOption>[
    ResponseOption(0, 'Not at all'),
    ResponseOption(1, 'Slightly'),
    ResponseOption(2, 'Moderately'),
    ResponseOption(3, 'Very'),
    ResponseOption(4, 'Extremely'),
  ]);

  late final Map<int, int> _answers = widget.previewMode
      ? <int, int>{}
      : widget.controller.latestLabQuestionnaireDraft(
          instrument: PostTaskRatingInstrument.instrumentVersion,
          phase: LabAssessmentPhase.postFirstExperiment,
        );
  int _page = 0;
  bool _submitting = false;

  List<PostTaskRatingItem> get _items =>
      PostTaskRatingInstrument.items.skip(_page * 2).take(2).toList();
  bool get _pageComplete =>
      _items.every((item) => _answers.containsKey(item.number));

  void _answer(PostTaskRatingItem item, int value) {
    setState(() => _answers[item.number] = value);
    if (!widget.previewMode) {
      unawaited(
        widget.controller.saveLabQuestionnaireDraft(
          instrument: PostTaskRatingInstrument.instrumentVersion,
          phase: LabAssessmentPhase.postFirstExperiment,
          responses: _answers,
        ),
      );
    }
  }

  Future<void> _next() async {
    if (_page < 2) {
      setState(() => _page++);
      return;
    }
    if (widget.previewMode) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await widget.controller.submitLabPostTaskRating(
        PostTaskRatingResponse(_answers),
      );
      widget.onComplete?.call();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Post-Task Stress and Experience Rating')),
    body: SafeArea(
      child: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              key: ValueKey<int>(_page),
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              children: <Widget>[
                const Text(PostTaskRatingInstrument.instructions),
                const SizedBox(height: 16),
                for (final item in _items) ...<Widget>[
                  Text(
                    'Question ${item.number} of 5 · ${item.label}',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    item.prompt,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 10),
                  DiscreteResponseSlider(
                    key: Key('post-task-response-${item.number}'),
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
                  onPressed: _page > 0 && !_submitting
                      ? () => setState(() => _page--)
                      : null,
                  child: const Text('Back'),
                ),
                const Spacer(),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                  onPressed: _pageComplete && !_submitting ? _next : null,
                  child: Text(_page == 2 ? 'Submit' : 'Continue'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
