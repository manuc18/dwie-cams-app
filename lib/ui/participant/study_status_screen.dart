import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../sensing/sensing_service.dart';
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
        const Card(
          child: ListTile(
            leading: Icon(Icons.lock_outline),
            title: Text('Stored securely'),
            subtitle: Text(
              'Study records are encrypted and remain on this phone until researcher export.',
            ),
          ),
        ),
      ],
    );
  }
}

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
