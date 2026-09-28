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
    this.previewMode = false,
    super.key,
  });
  final AppController controller;
  final bool startAttempt;
  final bool previewMode;
  @override
  State<CbiSScreen> createState() => _CbiSScreenState();
}

final class _CbiSScreenState extends State<CbiSScreen> {
  final Map<int, int> _answers = <int, int>{};
  var _page = 0;
  String? _attemptId;
  bool _finished = false;
  bool _returnToReview = false;

  static const _itemsPerPage = 3;
  static const _pageCount = 9;

  List<CbiSQuestion> get _pageQuestions => CbiSInstrument.questions
      .skip(_page * _itemsPerPage)
      .take(_itemsPerPage)
      .toList(growable: false);

  bool get _pageComplete =>
      _pageQuestions.every((question) => _answers.containsKey(question.number));

  void _continue() {
    setState(() {
      if (_returnToReview) {
        _returnToReview = false;
        _page = _pageCount;
      } else {
        _page++;
      }
    });
  }

  void _back() {
    setState(() {
      if (_returnToReview) {
        _returnToReview = false;
        _page = _pageCount;
      } else {
        _page--;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    if (!widget.previewMode) {
      _answers.addAll(widget.controller.latestCbiSDraft());
    }
    final missing = CbiSInstrument.questions.indexWhere(
      (q) => !_answers.containsKey(q.number),
    );
    _page = missing < 0 ? _pageCount : missing ~/ _itemsPerPage;
    if (widget.startAttempt && !widget.previewMode) unawaited(_startAttempt());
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
    return Scaffold(
      appBar: AppBar(title: const Text('Student well-being check')),
      body: SafeArea(child: _page < _pageCount ? _questions() : _review()),
    );
  }

  Widget _questions() {
    final questions = _pageQuestions;
    final first = questions.first.number;
    final last = questions.last.number;
    final progress = first == last
        ? 'Question $first of 25'
        : 'Questions $first–$last of 25';
    final headings = questions
        .map((question) => _heading(question.domain))
        .toSet()
        .join(' · ');
    return Column(
      children: <Widget>[
        Expanded(
          child: ListView(
            key: ValueKey<int>(_page),
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            children: <Widget>[
              Text(progress, style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 6),
              Text(
                headings,
                key: const Key('cbi-page-category'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 16),
              for (final question in questions) ...<Widget>[
                Text(
                  '${question.number}. ${question.prompt}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                DiscreteResponseSlider(
                  key: Key('cbi-response-${question.number}'),
                  scale: CbiSInstrument.scale,
                  value: _answers[question.number],
                  onChanged: (value) => _answer(question, value),
                ),
                const SizedBox(height: 20),
              ],
            ],
          ),
        ),
        Container(
          key: const Key('cbi-bottom-navigation'),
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
                onPressed: _page > 0 || _returnToReview ? _back : null,
                child: const Text('Back'),
              ),
              const Spacer(),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                onPressed: _pageComplete ? _continue : null,
                child: Text(
                  _returnToReview
                      ? 'Return to review'
                      : _page == _pageCount - 1
                      ? 'Review answers'
                      : 'Continue',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _answer(CbiSQuestion question, int value) {
    setState(() => _answers[question.number] = value);
    if (!widget.previewMode) {
      unawaited(
        widget.controller.saveCbiSDraft(_answers, attemptId: _attemptId),
      );
    }
  }

  Widget _review() {
    final complete = CbiSInstrument.questions.every(
      (question) => _answers.containsKey(question.number),
    );
    return SingleChildScrollView(
      key: const ValueKey<String>('cbi-review'),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'Review your answers',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          const Text('Tap any response to change it before submitting.'),
          const SizedBox(height: 12),
          for (final question in CbiSInstrument.questions)
            ListTile(
              key: Key('cbi-review-item-${question.number}'),
              contentPadding: EdgeInsets.zero,
              title: Text('${question.number}. ${question.prompt}'),
              subtitle: const Text('Answered'),
              trailing: Text(
                '${_answers[question.number]} · '
                '${CbiSInstrument.scale.labelFor(_answers[question.number]!)}',
              ),
              onTap: () => setState(() {
                _returnToReview = true;
                _page = (question.number - 1) ~/ _itemsPerPage;
              }),
            ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed:
                complete &&
                    (widget.previewMode || _attemptId != null) &&
                    !widget.controller.isBusy
                ? _submit
                : null,
            child: const Text('Submit CBI-S'),
          ),
          TextButton(
            onPressed: () => setState(() {
              _returnToReview = false;
              _page = 0;
            }),
            child: const Text('Change answers'),
          ),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    if (!widget.previewMode) {
      await widget.controller.submitCbiS(
        CbiSResponse(_answers),
        attemptId: _attemptId,
      );
    }
    _finished = true;
    if (mounted) Navigator.of(context).pop();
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
