import 'package:flutter/material.dart';

import '../../app/app_controller.dart';

final class HelpScreen extends StatelessWidget {
  const HelpScreen({
    required this.controller,
    this.onResearcherAccess,
    this.onTaskPreview,
    super.key,
  });

  final AppController controller;
  final VoidCallback? onResearcherAccess;
  final VoidCallback? onTaskPreview;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: <Widget>[
      Text(
        'Help and troubleshooting',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 12),
      Card(
        child: ListTile(
          leading: const Icon(Icons.badge_outlined),
          title: const Text('Your participant ID'),
          subtitle: Text(controller.enrollment!.participantId),
        ),
      ),
      const ExpansionTile(
        title: Text('A check-in is not available'),
        childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: <Widget>[
          Text(
            'Check-ins can only be submitted during their displayed local-time window. Completed answers cannot be edited.',
          ),
        ],
      ),
      const ExpansionTile(
        title: Text('Collection needs attention'),
        childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: <Widget>[
          Text(
            'Open Android Settings and restore the access requested during study setup. Collection continues wherever access remains available.',
          ),
        ],
      ),
      const SizedBox(height: 16),
      const Text(
        'For study questions, contact the DWIE research team using the information supplied during consent.',
      ),
      if (onTaskPreview != null) ...<Widget>[
        const SizedBox(height: 24),
        const Divider(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.bug_report_outlined),
          title: const Text('UI test tools'),
          subtitle: const Text(
            'Preview study tasks without changing participant data.',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: onTaskPreview,
        ),
      ],
      if (onResearcherAccess != null) ...<Widget>[
        const SizedBox(height: 32),
        const Divider(),
        TextButton.icon(
          onPressed: onResearcherAccess,
          icon: const Icon(Icons.admin_panel_settings_outlined),
          label: const Text('Researcher access'),
        ),
      ],
    ],
  );
}
