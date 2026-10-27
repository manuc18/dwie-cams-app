import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../study/lab_assessment.dart';
import '../../study/study_models.dart';
import 'cbi_s_screen.dart';
import 'ema_screen.dart';
import 'flanker_screen.dart';
import 'pss10_screen.dart';
import 'post_task_rating_screen.dart';
import 'pvt_screen.dart';
import 'vas_f_screen.dart';

final class TaskPreviewScreen extends StatelessWidget {
  const TaskPreviewScreen({required this.controller, super.key});

  final AppController controller;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Task preview')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: <Widget>[
          Text(
            'UI test tools',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          const Text(
            'Open any task immediately. Preview answers and results are not saved to study data.',
          ),
          const SizedBox(height: 20),
          _TaskTile(
            title: 'Morning EMA',
            subtitle: 'Five morning check-in questions',
            icon: Icons.wb_sunny_outlined,
            onTap: () => _open(
              context,
              EmaScreen(
                controller: controller,
                period: EmaPeriod.morning,
                startAttempt: false,
                previewMode: true,
              ),
            ),
          ),
          _TaskTile(
            title: 'Evening EMA',
            subtitle: 'Five evening check-in questions',
            icon: Icons.nights_stay_outlined,
            onTap: () => _open(
              context,
              EmaScreen(
                controller: controller,
                period: EmaPeriod.evening,
                startAttempt: false,
                previewMode: true,
              ),
            ),
          ),
          _TaskTile(
            title: 'PVT-B',
            subtitle: 'Instructions, practice, and reaction-time UI',
            icon: Icons.timer_outlined,
            onTap: () => _open(
              context,
              PvtScreen(
                controller: controller,
                period: EmaPeriod.morning,
                previewMode: true,
              ),
            ),
          ),
          _TaskTile(
            title: 'Flanker',
            subtitle: 'Instructions, fixation, arrows, and controls',
            icon: Icons.compare_arrows,
            onTap: () => _open(
              context,
              FlankerScreen(
                controller: controller,
                seed: 42,
                previewMode: true,
              ),
            ),
          ),
          _TaskTile(
            title: 'CBI-S',
            subtitle: 'All 25 student well-being questions',
            icon: Icons.fact_check_outlined,
            onTap: () => _open(
              context,
              CbiSScreen(
                controller: controller,
                startAttempt: false,
                previewMode: true,
              ),
            ),
          ),
          _TaskTile(
            title: 'Lab day PSS-10',
            subtitle: 'Ten pre-experiment stress questions',
            icon: Icons.tune,
            onTap: () => _open(
              context,
              Pss10Screen(controller: controller, previewMode: true),
            ),
          ),
          _TaskTile(
            title: 'Lab day post-task rating',
            subtitle: 'Five ratings after the first lab experiment',
            icon: Icons.rate_review_outlined,
            onTap: () => _open(
              context,
              PostTaskRatingScreen(controller: controller, previewMode: true),
            ),
          ),
          _TaskTile(
            title: 'Lab day VAS-F · Before experiment',
            subtitle: 'Pre-experiment fatigue sliders',
            icon: Icons.linear_scale,
            onTap: () => _open(
              context,
              VasFScreen(
                controller: controller,
                phase: LabAssessmentPhase.preExperiment,
                previewMode: true,
              ),
            ),
          ),
          _TaskTile(
            title: 'Lab day VAS-F · After experiment',
            subtitle: 'Post-experiment fatigue sliders',
            icon: Icons.linear_scale,
            onTap: () => _open(
              context,
              VasFScreen(
                controller: controller,
                phase: LabAssessmentPhase.postExperiment,
                previewMode: true,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Future<void> _open(BuildContext context, Widget screen) => Navigator.of(
    context,
  ).push<void>(MaterialPageRoute<void>(builder: (_) => screen));
}

final class _TaskTile extends StatelessWidget {
  const _TaskTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    ),
  );
}
