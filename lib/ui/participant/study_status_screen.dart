import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../sensing/sensing_service.dart';
import '../../study/study_models.dart';
import '../../study/task_schedule.dart';
import '../../sync/status_sync_coordinator.dart';
import '../../sync/task_result_sync.dart';
import '../../sync/final_archive_coordinator.dart';
import '../setup/permission_setup_screen.dart';

final class StudyStatusScreen extends StatelessWidget {
  const StudyStatusScreen({required this.controller, super.key});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final schedule = controller.schedule!;
    final health = controller.collectionHealth;
    final guidance = _guidanceFor(health);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: <Widget>[
        Card(
          child: ListTile(
            leading: const Icon(Icons.calendar_month_outlined),
            title: const Text('Study dates'),
            subtitle: Text(
              '${_date(schedule.startDate)} — ${_date(schedule.endDate)}',
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(
                      guidance == null
                          ? Icons.check_circle_outline
                          : Icons.info_outline,
                      color: guidance == null
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            guidance?.title ?? 'On-device collection',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(guidance?.body ?? _healthText(health.state)),
                        ],
                      ),
                    ),
                  ],
                ),
                if (guidance != null) ...<Widget>[
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: controller.isBusy
                        ? null
                        : () => _performAction(
                            context,
                            controller,
                            guidance.action,
                          ),
                    child: Text(guidance.action.label),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Your study tasks remain available while collection is checked.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(switch (controller.currentPhase!) {
                  StudyPhase.preStudy => 'Your study has not started yet',
                  StudyPhase.complete => 'Your study period has ended',
                  _ => 'Day ${schedule.ordinalDayAt(controller.today)} of 15',
                }, style: Theme.of(context).textTheme.titleMedium),
                if (controller.currentPhase != StudyPhase.preStudy &&
                    controller.currentPhase != StudyPhase.complete) ...<Widget>[
                  const SizedBox(height: 8),
                  for (final period in EmaPeriod.values)
                    Text(_completionText(controller, period)),
                  if (controller.currentPhase == StudyPhase.lab)
                    Text(
                      controller.snapshot!.labEnded
                          ? 'Lab visit: completed'
                          : 'Lab visit: not completed',
                    ),
                ],
                const SizedBox(height: 8),
                const Text('Completion is based on tasks saved on this phone.'),
              ],
            ),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.sync_outlined),
            title: Text(_syncTitle(controller.syncResult)),
            subtitle: Text(_syncBody(controller.syncResult)),
          ),
        ),
        if (AppController.taskResultsPilot)
          Card(
            child: ListTile(
              leading: const Icon(Icons.insights_outlined),
              title: const Text('Task score sync'),
              subtitle: Text(switch (controller.taskResultSyncState) {
                TaskResultSyncState.unavailable =>
                  'Unavailable for this enrollment.',
                TaskResultSyncState.noResults =>
                  'Waiting for a saved task score.',
                TaskResultSyncState.received =>
                  'Server received all eligible task scores.',
                TaskResultSyncState.waiting =>
                  'Waiting to sync. Reopen the app when online.',
              }),
            ),
          ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.upload_file_outlined),
            title: Text(_archiveTitle(controller.finalArchiveState)),
            subtitle: Text(_archiveBody(controller.finalArchiveState)),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.lock_outline),
            title: const Text('Stored securely'),
            subtitle: Text(
              'Full study records remain on this phone, encrypted, including after a confirmed final upload. '
              'Status sync shares task completion and collection health only. '
              '${controller.finalArchiveState == FinalArchiveState.notEnabled ? 'Ask your researcher about manual encrypted export.' : 'When enabled, the final encrypted archive is sent after the study ends.'}',
            ),
          ),
        ),
      ],
    );
  }
}

String _archiveTitle(FinalArchiveState state) => switch (state) {
  FinalArchiveState.notEnabled => 'Final upload is not enabled',
  FinalArchiveState.notComplete => 'Final upload waits for study completion',
  FinalArchiveState.pending => 'Final upload pending',
  FinalArchiveState.received => 'Final upload received',
  FinalArchiveState.needsAttention => 'Final upload needs attention',
};

String _archiveBody(FinalArchiveState state) => switch (state) {
  FinalArchiveState.notEnabled =>
    'Your study records stay on this phone. Ask your researcher about manual encrypted export.',
  FinalArchiveState.notComplete =>
    'The encrypted final archive is prepared after the last study day closes.',
  FinalArchiveState.pending =>
    'The encrypted archive is waiting for server confirmation. Open the app with a connection to retry.',
  FinalArchiveState.received =>
    'The server confirmed receipt of the encrypted final archive. Your local copy is kept.',
  FinalArchiveState.needsAttention =>
    'Ask your researcher to check the final transfer. Keep the app and saved study records on this phone.',
};

String _completionText(AppController controller, EmaPeriod period) {
  final progress = controller.currentBatteryProgress(period);
  final label = period == EmaPeriod.morning ? 'Morning' : 'Evening';
  if (progress.tasks.isEmpty) return '$label: no tasks scheduled';
  final completed = progress.tasks
      .where((task) => task.state == BatteryTaskState.completed)
      .length;
  return '$label: $completed of ${progress.tasks.length} tasks completed';
}

String _syncTitle(SyncResult result) => switch (result) {
  SyncResult.notEnabled => 'Status sync is not enabled',
  SyncResult.notPaired => 'Status sync is not paired',
  SyncResult.pending => 'Status sync pending',
  SyncResult.received => 'Status received',
  SyncResult.needsAttention => 'Status sync needs attention',
};

String _syncBody(SyncResult result) => switch (result) {
  SyncResult.notEnabled =>
    'Your study tasks continue to be saved on this phone.',
  SyncResult.notPaired =>
    'Ask your researcher about supervised status pairing.',
  SyncResult.pending =>
    'Saved status is waiting for confirmation. It will retry when a connection is available.',
  SyncResult.received =>
    'The server confirmed receipt of the last synced status.',
  SyncResult.needsAttention =>
    'Your saved study records are safe. Ask your researcher to check status sync.',
};

enum _RecoveryAction {
  reviewSetup('Review setup'),
  retry('Retry collection');

  const _RecoveryAction(this.label);
  final String label;
}

typedef _RecoveryGuidance = ({
  String title,
  String body,
  _RecoveryAction action,
});

_RecoveryGuidance? _guidanceFor(CollectionHealth health) {
  if (health.state == CollectionHealthState.collecting ||
      health.state == CollectionHealthState.notStarted) {
    return null;
  }
  return switch (health.code) {
    'battery_optimization_required' => (
      title: 'Allow background activity',
      body:
          'Open Android Settings and allow DWIE Study to run in the background. '
          'The wording can vary by phone brand.',
      action: _RecoveryAction.reviewSetup,
    ),
    'activity_permission_required' => (
      title: 'Allow physical activity',
      body:
          'Physical activity access is needed to record step-count context. '
          'Location is not collected.',
      action: _RecoveryAction.reviewSetup,
    ),
    'usage_access_required' => (
      title: 'Allow usage access',
      body:
          'Usage access is needed to record time in broad app categories. '
          'App names and content are not retained.',
      action: _RecoveryAction.reviewSetup,
    ),
    'notification_permission_required' => (
      title: 'Allow study reminders',
      body: 'Notification access is needed for morning and evening reminders.',
      action: _RecoveryAction.reviewSetup,
    ),
    'permission_status_unavailable' => (
      title: 'Check study access',
      body: 'Android access could not be checked. Review each setup item.',
      action: _RecoveryAction.reviewSetup,
    ),
    'foreground_service_start_failed' ||
    'sensing_reported_attention' ||
    null => (
      title: 'Background collection paused',
      body:
          'DWIE Study could not resume approved background collection. '
          'Check your connection and try again.',
      action: _RecoveryAction.retry,
    ),
    _ => (
      title: 'Collection needs attention',
      body:
          'Your saved study data is safe. Try restarting background collection.',
      action: _RecoveryAction.retry,
    ),
  };
}

Future<void> _performAction(
  BuildContext context,
  AppController controller,
  _RecoveryAction action,
) async {
  switch (action) {
    case _RecoveryAction.reviewSetup:
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => PermissionSetupScreen(controller: controller),
        ),
      );
    case _RecoveryAction.retry:
      await controller.retryCollection();
  }
}

String _healthText(CollectionHealthState state) => switch (state) {
  CollectionHealthState.attentionNeeded => 'Some collection needs attention',
  CollectionHealthState.stopped => 'Collection stopped',
  CollectionHealthState.notStarted => 'Collection is ready',
  CollectionHealthState.collecting => 'Collection is active',
};

String _date(DateTime date) {
  const months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}
