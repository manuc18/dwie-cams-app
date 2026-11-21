import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../sensing/sensing_service.dart';

final class PermissionSetupScreen extends StatefulWidget {
  const PermissionSetupScreen({required this.controller, super.key});

  final AppController controller;

  @override
  State<PermissionSetupScreen> createState() => _PermissionSetupScreenState();
}

final class _PermissionSetupScreenState extends State<PermissionSetupScreen>
    with WidgetsBindingObserver {
  AppController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(controller.onAppResumed());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Study setup')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: <Widget>[
          Text(
            'Set up study access',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          const Text(
            'Allow all four study permissions to finish setup. '
            'If Android cannot check a permission, recheck access or ask your researcher for help.',
          ),
          const SizedBox(height: 20),
          for (final kind in PermissionKind.values)
            _PermissionCard(
              kind: kind,
              state:
                  controller.permissions[kind] ?? PermissionState.unavailable,
              onPressed: () => controller.requestPermission(kind),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: controller.isBusy || !controller.canCompleteSetup
                ? null
                : controller.completeSetup,
            child: const Text('Continue'),
          ),
          TextButton(
            onPressed: controller.isBusy ? null : controller.onAppResumed,
            child: const Text('Recheck permissions'),
          ),
        ],
      ),
    ),
  );
}

final class _PermissionCard extends StatelessWidget {
  const _PermissionCard({
    required this.kind,
    required this.state,
    required this.onPressed,
  });

  final PermissionKind kind;
  final PermissionState state;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final details = _details(kind);
    final allowed = state == PermissionState.allowed;
    final unavailable = state == PermissionState.unavailable;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            CircleAvatar(
              backgroundColor: allowed
                  ? Theme.of(context).colorScheme.primaryContainer
                  : Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Icon(details.icon),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    details.title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(details.body),
                  const SizedBox(height: 10),
                  Text(
                    switch (state) {
                      PermissionState.allowed => 'Allowed',
                      PermissionState.needsSetup => 'Needs setup',
                      PermissionState.unavailable => 'Unavailable',
                    },
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: allowed
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ),
            ),
            if (!allowed)
              TextButton(
                key: Key('permission-${kind.name}'),
                onPressed: unavailable ? null : onPressed,
                child: const Text('Set up'),
              ),
          ],
        ),
      ),
    );
  }
}

({String title, String body, IconData icon}) _details(
  PermissionKind kind,
) => switch (kind) {
  PermissionKind.notifications => (
    title: 'Check-in reminders',
    body: 'Two quiet reminders help you complete each daily check-in.',
    icon: Icons.notifications_none,
  ),
  PermissionKind.physicalActivity => (
    title: 'Movement and steps',
    body: 'Provides everyday activity context without collecting location.',
    icon: Icons.directions_walk,
  ),
  PermissionKind.usageAccess => (
    title: 'App-use categories',
    body:
        'About every 15 minutes, records time by broad category while study '
        'collection is active—never app names, activity inside apps, or content.',
    icon: Icons.apps_outlined,
  ),
  PermissionKind.batteryOptimization => (
    title: 'Background collection',
    body:
        'Open Android Settings and allow DWIE Study to run in the background. '
        'This helps keep approved collection active when the screen is off.',
    icon: Icons.battery_saver_outlined,
  ),
};
