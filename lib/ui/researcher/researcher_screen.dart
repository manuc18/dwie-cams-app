import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/app_controller.dart';
import '../../export/study_export_service.dart';
import '../../storage/researcher_authenticator.dart';
import '../../storage/export_passphrase_store.dart';

typedef ExportShare = Future<void> Function(String path);

final class ResearcherScreen extends StatefulWidget {
  const ResearcherScreen({
    required this.controller,
    required this.authenticator,
    required this.exportPassphraseStore,
    required this.exportService,
    this.shareExport,
    super.key,
  });

  final AppController controller;
  final ResearcherAuthenticator authenticator;
  final ExportPassphraseStore exportPassphraseStore;
  final StudyExporter exportService;
  final ExportShare? shareExport;

  @override
  State<ResearcherScreen> createState() => _ResearcherScreenState();
}

final class _ResearcherScreenState extends State<ResearcherScreen> {
  int? _recordCount;
  bool? _hasPassphrase;
  var _exportBusy = false;

  @override
  void initState() {
    super.initState();
    _loadCount();
    _loadPassphraseState();
  }

  Future<void> _loadCount() async {
    final snapshot = await widget.controller.repositorySnapshot();
    if (mounted) setState(() => _recordCount = snapshot.recordCount);
  }

  Future<void> _loadPassphraseState() async {
    final hasPassphrase = (await widget.exportPassphraseStore.load()) != null;
    if (mounted) setState(() => _hasPassphrase = hasPassphrase);
  }

  @override
  Widget build(BuildContext context) {
    final enrollment = widget.controller.enrollment!;
    final schedule = widget.controller.schedule!;
    return Scaffold(
      appBar: AppBar(title: const Text('Researcher tools')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: <Widget>[
            Text(
              'Active deployment',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: <Widget>[
                  ListTile(
                    title: const Text('Participant'),
                    subtitle: Text(enrollment.participantId),
                  ),
                  ListTile(
                    title: const Text('Deployment'),
                    subtitle: Text(enrollment.deploymentId),
                  ),
                  ListTile(
                    title: const Text('Protocol'),
                    subtitle: Text(enrollment.protocolVersion),
                  ),
                  ListTile(
                    title: const Text('Study window'),
                    subtitle: Text(
                      '${_date(schedule.startDate)} — ${_date(schedule.endDate)}',
                    ),
                  ),
                  ListTile(
                    title: const Text('Encrypted records'),
                    subtitle: Text('${_recordCount ?? '…'}'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _exportBusy || _hasPassphrase == null
                  ? null
                  : _createOrConfigureExport,
              icon: const Icon(Icons.lock_outline),
              label: const Text('Create encrypted export'),
            ),
            const SizedBox(height: 8),
            Text(
              _hasPassphrase == true
                  ? 'Study export passphrase configured'
                  : 'Set the study-wide passphrase once before the first export.',
            ),
            if (_hasPassphrase == true)
              TextButton(
                onPressed: _exportBusy
                    ? null
                    : () => _showPassphraseDialog(replacing: true),
                child: const Text('Change study export passphrase'),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _showResetDialog,
              icon: const Icon(Icons.archive_outlined),
              label: const Text('Archive and reset'),
            ),
            const SizedBox(height: 12),
            const Text(
              'Reset always preserves the encrypted deployment archive. It never deletes study data.',
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createOrConfigureExport() async {
    final passphrase = await widget.exportPassphraseStore.load();
    if (passphrase == null) {
      await _showPassphraseDialog(replacing: false);
      return;
    }
    setState(() => _exportBusy = true);
    try {
      final snapshot = await widget.controller.repositorySnapshot();
      final exportPath = await widget.exportService.createExport(
        snapshot,
        password: passphrase,
      );
      await (widget.shareExport ?? _share)(exportPath);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Encrypted export created')),
        );
      }
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Export failed: $error')));
      }
    } finally {
      if (mounted) setState(() => _exportBusy = false);
    }
  }

  Future<void> _showPassphraseDialog({required bool replacing}) async {
    final password = TextEditingController();
    final confirmation = TextEditingController();
    String? error;
    var busy = false;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setDialogState) => AlertDialog(
          title: Text(
            replacing
                ? 'Change study export passphrase'
                : 'Set study export passphrase',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  replacing
                      ? 'New exports will use this passphrase. Existing files keep their original passphrase.'
                      : 'Set this once for the DWIE study and back it up in the approved institutional password manager.',
                ),
                TextField(
                  key: const Key('export-password'),
                  controller: password,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Export password',
                  ),
                ),
                TextField(
                  key: const Key('confirm-export-password'),
                  controller: confirmation,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Confirm password',
                  ),
                ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (password.text != confirmation.text) {
                        setDialogState(() => error = 'Passwords do not match');
                        return;
                      }
                      if (password.text.length < 12) {
                        setDialogState(
                          () => error = 'Use at least 12 characters',
                        );
                        return;
                      }
                      setDialogState(() => busy = true);
                      try {
                        await widget.exportPassphraseStore.save(password.text);
                        if (mounted) setState(() => _hasPassphrase = true);
                        if (dialogContext.mounted) Navigator.pop(dialogContext);
                      } on Object catch (caught) {
                        setDialogState(() {
                          busy = false;
                          error = 'Could not save passphrase: $caught';
                        });
                      }
                    },
              child: const Text('Save passphrase'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showResetDialog() async {
    final participant = widget.controller.enrollment!.participantId;
    final deployment = widget.controller.enrollment!.deploymentId;
    final typedId = TextEditingController();
    final pin = TextEditingController();
    String? error;
    var busy = false;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setDialogState) => AlertDialog(
          title: const Text('Archive and reset deployment?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('Participant $participant\nDeployment $deployment'),
                const SizedBox(height: 8),
                const Text(
                  'The current encrypted database will be preserved as an archive.',
                ),
                TextField(
                  key: const Key('reset-participant-id'),
                  controller: typedId,
                  decoration: const InputDecoration(
                    labelText: 'Type participant ID',
                  ),
                ),
                TextField(
                  key: const Key('reset-pin'),
                  controller: pin,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Researcher PIN',
                  ),
                ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (typedId.text != participant) {
                        setDialogState(
                          () => error = 'Participant ID does not match',
                        );
                        return;
                      }
                      setDialogState(() => busy = true);
                      try {
                        if (!await widget.authenticator.authenticate(
                          pin.text,
                        )) {
                          setDialogState(() {
                            busy = false;
                            error = 'Incorrect PIN';
                          });
                          return;
                        }
                        final archivePath = await widget.controller
                            .archiveAndReset();
                        if (!dialogContext.mounted) return;
                        Navigator.pop(dialogContext);
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          SnackBar(
                            content: Text('Archive preserved at $archivePath'),
                          ),
                        );
                        Navigator.of(
                          dialogContext,
                        ).popUntil((Route<dynamic> route) => route.isFirst);
                      } on Object catch (caught) {
                        setDialogState(() {
                          busy = false;
                          error = 'Reset failed: $caught';
                        });
                      }
                    },
              child: const Text('Preserve and reset'),
            ),
          ],
        ),
      ),
    );
  }

  static Future<void> _share(String exportPath) async {
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[XFile(exportPath)],
        subject: 'DWIE encrypted study export',
      ),
    );
  }
}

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
