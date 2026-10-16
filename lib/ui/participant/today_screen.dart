import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../sensing/sensing_service.dart';
import '../../storage/researcher_authenticator.dart';
import '../../study/study_engine.dart';
import '../../study/study_models.dart';
import '../../study/task_schedule.dart';
import 'battery_screen.dart';
import 'lab_session_screen.dart';

final class TodayScreen extends StatelessWidget {
  const TodayScreen({
    required this.controller,
    this.researcherAuthenticator,
    super.key,
  });

  final AppController controller;
  final ResearcherAuthenticator? researcherAuthenticator;

  @override
  Widget build(BuildContext context) {
    final schedule = controller.schedule!;
    final timestamp = controller.currentTimestamp;
    final day = schedule.ordinalDayAt(timestamp.localCalendarDate);
    final phase = schedule.phaseAt(timestamp.localCalendarDate);
    final snapshot = controller.snapshot!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: <Widget>[
        Text(
          _phaseLabel(phase, day),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 6),
        Text(_dayMessage(phase)),
        const SizedBox(height: 18),
        _CollectionCard(controller: controller),
        if (phase == StudyPhase.lab) ...<Widget>[
          const SizedBox(height: 12),
          _LabCard(
            controller: controller,
            snapshot: snapshot,
            authenticator: researcherAuthenticator,
          ),
        ],
        const SizedBox(height: 20),
        Text(
          'Today’s check-ins',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 10),
        for (final period in EmaPeriod.values)
          if (controller.currentBatteryPlan(period).tasks.isNotEmpty)
            _BatteryCard(controller: controller, period: period),
      ],
    );
  }
}

final class _CollectionCard extends StatelessWidget {
  const _CollectionCard({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final needsAttention =
        controller.collectionHealth.state ==
            CollectionHealthState.attentionNeeded ||
        controller.collectionHealth.state == CollectionHealthState.stopped;
    return Card(
      child: ListTile(
        leading: Icon(
          needsAttention ? Icons.info_outline : Icons.check_circle_outline,
          color: needsAttention
              ? Theme.of(context).colorScheme.error
              : Theme.of(context).colorScheme.primary,
        ),
        title: Text(switch (controller.collectionHealth.state) {
          CollectionHealthState.collecting => 'Collection active',
          CollectionHealthState.notStarted => 'Collection ready',
          _ => 'Collection needs attention',
        }),
        subtitle: Text(
          needsAttention
              ? controller.collectionHealth.message ??
                    'Open Study status for details.'
              : controller.collectionHealth.state ==
                    CollectionHealthState.collecting
              ? 'Approved study signals are being stored securely on this phone.'
              : 'Background collection is starting. Study tasks remain available.',
        ),
      ),
    );
  }
}

final class _BatteryCard extends StatelessWidget {
  const _BatteryCard({required this.controller, required this.period});

  final AppController controller;
  final EmaPeriod period;

  @override
  Widget build(BuildContext context) {
    final window = controller.schedule!.emaWindow(controller.today, period);
    final now = controller.currentTimestamp.wallClock;
    final plan = controller.currentBatteryPlan(period);
    final progress = controller.currentBatteryProgress(period);
    final completed = progress.isComplete;
    final isOpen =
        window.contains(now) &&
        controller.currentPhase != StudyPhase.preStudy &&
        controller.currentPhase != StudyPhase.complete;
    final title = period == EmaPeriod.morning
        ? 'Morning tasks'
        : 'Evening tasks';
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (completed)
                  const Icon(Icons.check_circle, color: Colors.green),
              ],
            ),
            const SizedBox(height: 6),
            Text(plan.tasks.map(_taskName).join('  ·  ')),
            const SizedBox(height: 6),
            Text(
              completed
                  ? '${_periodName(period)} completed'
                  : isOpen
                  ? 'Open now until ${_formatClock(window.closesAt)}'
                  : now.isBefore(window.opensAt)
                  ? '${_periodName(period)} opens at ${_formatClock(window.opensAt)}'
                  : '${_periodName(period)} window closed',
            ),
            if (isOpen && !completed) ...<Widget>[
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () async {
                  await Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          BatteryScreen(controller: controller, period: period),
                    ),
                  );
                },
                child: Text(
                  progress.tasks.any(
                        (task) => task.state != BatteryTaskState.pending,
                      )
                      ? 'Continue tasks'
                      : 'Start tasks',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

final class _LabCard extends StatelessWidget {
  const _LabCard({
    required this.controller,
    required this.snapshot,
    required this.authenticator,
  });

  final AppController controller;
  final StudySnapshot snapshot;
  final ResearcherAuthenticator? authenticator;

  @override
  Widget build(BuildContext context) => Card(
    color: Theme.of(context).colorScheme.secondaryContainer,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'Laboratory session',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          if (snapshot.labEnded)
            const Text('Lab session complete')
          else
            FilledButton(
              onPressed: controller.isBusy || authenticator == null
                  ? null
                  : () async {
                      await Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => LabSessionScreen(
                            controller: controller,
                            authenticator: authenticator!,
                          ),
                        ),
                      );
                    },
              child: const Text('Ask researcher to unlock'),
            ),
          if (authenticator == null && !snapshot.labEnded)
            const Text(
              'Researcher PIN access is not configured on this build.',
            ),
        ],
      ),
    ),
  );
}

String _phaseLabel(StudyPhase phase, int day) => switch (phase) {
  StudyPhase.preStudy => 'Study begins soon',
  StudyPhase.baseline => 'Baseline · Day $day',
  StudyPhase.lab => 'Lab day · Day $day',
  StudyPhase.followUp => 'Follow-up · Day $day',
  StudyPhase.complete => 'Study complete',
};

String _dayMessage(StudyPhase phase) => switch (phase) {
  StudyPhase.preStudy => 'No collection is scheduled today.',
  StudyPhase.baseline =>
    'Continue your normal routine and complete both short check-ins.',
  StudyPhase.lab =>
    'Use the laboratory controls with a member of the study team.',
  StudyPhase.followUp =>
    'Thank you for continuing through the follow-up period.',
  StudyPhase.complete =>
    'Thank you. Your study period has ended. Check Status for transfer confirmation.',
};

String _periodName(EmaPeriod period) =>
    period == EmaPeriod.morning ? 'Morning' : 'Evening';

String _taskName(TaskKind task) => switch (task) {
  TaskKind.ema => 'EMA',
  TaskKind.pvt => 'PVT',
  TaskKind.flanker => 'Flanker',
  TaskKind.cbiS => 'CBI-S',
};

String _formatClock(DateTime value) {
  final hour = value.hour % 12 == 0 ? 12 : value.hour % 12;
  final minute = value.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${value.hour < 12 ? 'AM' : 'PM'}';
}
