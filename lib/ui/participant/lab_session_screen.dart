import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../storage/researcher_authenticator.dart';
import '../../study/lab_assessment.dart';
import 'lab_gate_screen.dart';
import 'pss10_screen.dart';
import 'post_task_rating_screen.dart';
import 'vas_f_screen.dart';

final class LabSessionScreen extends StatefulWidget {
  const LabSessionScreen({
    required this.controller,
    required this.authenticator,
    super.key,
  });

  final AppController controller;
  final ResearcherAuthentication authenticator;

  @override
  State<LabSessionScreen> createState() => _LabSessionScreenState();
}

final class _LabSessionScreenState extends State<LabSessionScreen>
    with WidgetsBindingObserver {
  bool _authorized = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _authorized && mounted) {
      setState(() => _authorized = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _authorize() async {
    final stage = widget.controller.labAssessment!.stage;
    if (stage == LabWorkflowStage.locked) {
      await widget.controller.startLabSession();
    } else if (stage == LabWorkflowStage.firstExperiment) {
      await widget.controller.endFirstLabExperiment();
    } else if (stage == LabWorkflowStage.experiment) {
      await widget.controller.endLabExperiment();
    }
    if (mounted) setState(() => _authorized = true);
  }

  void _advanced() {
    if (!mounted) return;
    final stage = widget.controller.labAssessment!.stage;
    setState(() {
      if (stage == LabWorkflowStage.firstExperiment ||
          stage == LabWorkflowStage.experiment ||
          stage == LabWorkflowStage.complete) {
        _authorized = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final stage = widget.controller.labAssessment!.stage;
    if (stage == LabWorkflowStage.complete) {
      return const Scaffold(body: Center(child: Text('Lab session complete')));
    }
    if (!_authorized) {
      return Scaffold(
        appBar: AppBar(title: const Text('Laboratory session')),
        body: LabGateScreen(
          authenticator: widget.authenticator,
          message: stage == LabWorkflowStage.firstExperiment
              ? 'The first experiment is in progress. Ask the researcher to unlock the post-task rating when it ends.'
              : stage == LabWorkflowStage.experiment
              ? 'The second experiment is in progress. Ask the researcher to unlock VAS-F after it ends.'
              : 'Ask the researcher to unlock the supervised assessment.',
          onAuthorized: _authorize,
        ),
      );
    }
    return switch (stage) {
      LabWorkflowStage.prePss10 => Pss10Screen(
        controller: widget.controller,
        onComplete: _advanced,
      ),
      LabWorkflowStage.postTaskRating => PostTaskRatingScreen(
        controller: widget.controller,
        onComplete: _advanced,
      ),
      LabWorkflowStage.preVasF => VasFScreen(
        controller: widget.controller,
        phase: LabAssessmentPhase.preExperiment,
        onComplete: _advanced,
      ),
      LabWorkflowStage.postVasF => VasFScreen(
        controller: widget.controller,
        phase: LabAssessmentPhase.postExperiment,
        onComplete: _advanced,
      ),
      LabWorkflowStage.firstExperiment ||
      LabWorkflowStage.experiment => Scaffold(
        appBar: AppBar(title: const Text('Laboratory session')),
        body: const Center(child: Text('Experiment in progress')),
      ),
      LabWorkflowStage.locked || LabWorkflowStage.complete => const SizedBox(),
    };
  }
}
