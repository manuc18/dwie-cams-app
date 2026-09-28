import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../study/study_models.dart';
import '../../study/study_schedule.dart';

final class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    required this.controller,
    this.onTaskPreview,
    super.key,
  });

  final AppController controller;
  final VoidCallback? onTaskPreview;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

final class _OnboardingScreenState extends State<OnboardingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _participantController = TextEditingController();
  final _protocolController = TextEditingController(
    text: StudySchema.protocolVersion,
  );
  var _step = 0;
  var _acknowledged = false;
  late DateTime _labDate;

  @override
  void initState() {
    super.initState();
    _labDate = widget.controller.today.add(const Duration(days: 7));
  }

  @override
  void dispose() {
    _participantController.dispose();
    _protocolController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: switch (_step) {
          0 => _Introduction(
            acknowledged: _acknowledged,
            onChanged: (bool value) => setState(() => _acknowledged = value),
            onContinue: _acknowledged ? () => setState(() => _step = 1) : null,
            onTaskPreview: widget.onTaskPreview,
          ),
          1 => _buildEnrollment(context),
          _ => _buildConfirmation(context),
        },
      ),
    ),
  );

  Widget _buildEnrollment(BuildContext context) => _PageFrame(
    key: const ValueKey<String>('enrollment'),
    eyebrow: 'Researcher setup',
    title: 'Set the study window',
    child: Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TextFormField(
            key: const Key('participant-id-field'),
            controller: _participantController,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Participant ID',
              hintText: 'DWIE-P001',
            ),
            validator: (String? value) =>
                Enrollment.isValidParticipantId(value ?? '')
                ? null
                : 'Use the format DWIE-P001',
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _protocolController,
            decoration: const InputDecoration(labelText: 'Protocol version'),
            validator: (String? value) => (value ?? '').trim().isEmpty
                ? 'Enter the approved protocol version'
                : null,
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.event_outlined),
              title: const Text('Laboratory visit'),
              subtitle: Text(_formatDate(_labDate)),
              trailing: TextButton(
                onPressed: () => _chooseDate(context),
                child: const Text('Change'),
              ),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () {
              if (_formKey.currentState?.validate() ?? false) {
                setState(() => _step = 2);
              }
            },
            child: const Text('Review enrollment'),
          ),
        ],
      ),
    ),
  );

  Widget _buildConfirmation(BuildContext context) {
    final preview = Enrollment(
      participantId: _participantController.text,
      labDate: _labDate,
      protocolVersion: _protocolController.text.trim(),
      deploymentId: 'preview',
      enrolledAt: widget.controller.today.toUtc(),
    );
    final schedule = StudySchedule(preview, const StudyProtocolConfig.phase1());
    return _PageFrame(
      key: const ValueKey<String>('confirmation'),
      eyebrow: preview.participantId,
      title: 'Confirm study dates',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _DateRow(
            label: 'Baseline begins',
            value: _formatDate(schedule.startDate),
          ),
          _DateRow(
            label: 'Laboratory visit',
            value: _formatDate(schedule.labDate),
          ),
          _DateRow(
            label: 'Follow-up ends',
            value: _formatDate(schedule.endDate),
          ),
          const SizedBox(height: 12),
          Text(
            'Protocol ${preview.protocolVersion}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: widget.controller.isBusy
                ? null
                : () async {
                    await widget.controller.enroll(
                      participantId: preview.participantId,
                      labDate: preview.labDate,
                      protocolVersion: preview.protocolVersion,
                    );
                  },
            child: const Text('Start setup'),
          ),
          TextButton(
            onPressed: () => setState(() => _step = 1),
            child: const Text('Go back'),
          ),
        ],
      ),
    );
  }

  Future<void> _chooseDate(BuildContext context) async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _labDate,
      firstDate: widget.controller.today,
      lastDate: widget.controller.today.add(const Duration(days: 365)),
    );
    if (selected != null && mounted) {
      setState(() => _labDate = selected);
    }
  }
}

final class _Introduction extends StatelessWidget {
  const _Introduction({
    required this.acknowledged,
    required this.onChanged,
    required this.onContinue,
    this.onTaskPreview,
  });

  final bool acknowledged;
  final ValueChanged<bool> onChanged;
  final VoidCallback? onContinue;
  final VoidCallback? onTaskPreview;

  @override
  Widget build(BuildContext context) => _PageFrame(
    key: const ValueKey<String>('introduction'),
    eyebrow: 'DWIE Research',
    title: 'Your 15-day DWIE study',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          'For seven days before and after your lab visit, this app records '
          'approved phone activity and invites you to two short check-ins each day.',
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        const SizedBox(height: 20),
        const _InfoCard(
          icon: Icons.shield_outlined,
          title: 'Only approved study data',
          body:
              'The app uses screen activity, app-use categories, movement or '
              'steps, battery, connectivity status, and check-in answers.',
        ),
        const _InfoCard(
          icon: Icons.visibility_off_outlined,
          title: 'Your private content stays private',
          body:
              'The app does not collect names, messages, audio, photos, video, '
              'precise location, or anything you type.',
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: acknowledged,
          onChanged: (bool? value) => onChanged(value ?? false),
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text(
            'I confirm the study team completed formal consent with me.',
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(onPressed: onContinue, child: const Text('Continue')),
        if (onTaskPreview != null) ...<Widget>[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('pre-enrollment-task-preview'),
            onPressed: onTaskPreview,
            icon: const Icon(Icons.bug_report_outlined),
            label: const Text('Preview tasks'),
          ),
          const SizedBox(height: 8),
          const Text(
            'Debug build only · preview responses are not saved',
            textAlign: TextAlign.center,
          ),
        ],
      ],
    ),
  );
}

final class _PageFrame extends StatelessWidget {
  const _PageFrame({
    required this.eyebrow,
    required this.title,
    required this.child,
    super.key,
  });

  final String eyebrow;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(24, 32, 24, 40),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              eyebrow.toUpperCase(),
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                letterSpacing: 1.4,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(title, style: Theme.of(context).textTheme.displaySmall),
            const SizedBox(height: 28),
            child,
          ],
        ),
      ),
    ),
  );
}

final class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(body),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

final class _DateRow extends StatelessWidget {
  const _DateRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: <Widget>[
        Expanded(child: Text(label)),
        Text(value, style: Theme.of(context).textTheme.titleMedium),
      ],
    ),
  );
}

String _formatDate(DateTime date) {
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
