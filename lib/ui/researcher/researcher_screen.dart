import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/app_controller.dart';
import '../../app/app_runtime.dart';
import '../../export/study_export_service.dart';
import '../../storage/researcher_authenticator.dart';
import '../../storage/export_passphrase_store.dart';
import '../../sync/pairing_client.dart';
import '../../sync/pairing_store.dart';

typedef ExportShare = Future<void> Function(String path);

final class ResearcherScreen extends StatefulWidget {
  const ResearcherScreen({
    required this.controller,
    required this.authenticator,
    required this.exportPassphraseStore,
    required this.exportService,
    this.shareExport,
    this.pairingClient,
    super.key,
  });

  final AppController controller;
  final ResearcherAuthenticator authenticator;
  final ExportPassphraseStore exportPassphraseStore;
  final StudyExporter exportService;
  final ExportShare? shareExport;
  final PairingClient? pairingClient;

  @override
  State<ResearcherScreen> createState() => _ResearcherScreenState();
}

final class _ResearcherScreenState extends State<ResearcherScreen> {
  int? _recordCount;
  bool? _hasPassphrase;
  var _exportBusy = false;
  PairingClient? _pairingClient;
  PairingState? _pairing;
  String? _pairingError;
  var _pairingLoaded = false;

  @override
  void initState() {
    super.initState();
    _loadCount();
    _loadPassphraseState();
    _loadPairing();
  }

  Future<void> _loadPairing() async {
    try {
      _pairingClient = widget.pairingClient ?? createConfiguredPairingClient();
      final state = await _pairingClient?.store.load();
      if (mounted) {
        setState(() {
          _pairing = state;
          _pairingLoaded = true;
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _pairingLoaded = true;
          _pairingError =
              'Pairing could not be read. Check the study build and secure storage with study support.';
        });
      }
    }
  }

  Future<void> _loadCount() async {
    final count = await widget.controller.repositoryRecordCount();
    if (mounted) setState(() => _recordCount = count);
  }

  Future<void> _loadPassphraseState() async {
    final hasPassphrase =
        (await widget.exportPassphraseStore.loadForDeployment(
          widget.controller.enrollment!.deploymentId,
        )) !=
        null;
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
                    subtitle: Text(
                      widget.controller.effectiveProtocolVersion ==
                              enrollment.protocolVersion
                          ? enrollment.protocolVersion
                          : '${widget.controller.effectiveProtocolVersion} (original enrollment ${enrollment.protocolVersion})',
                    ),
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
            if (widget.controller.canUpgradeLabProtocol) ...<Widget>[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _showLabProtocolUpgradeDialog,
                icon: const Icon(Icons.science_outlined),
                label: const Text('Add new lab-day sequence (protocol 1.5)'),
              ),
              const Text(
                'For an existing protocol 1.4 enrollment only. Available until the lab session starts; study dates, records, and remote pairing remain unchanged.',
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _exportBusy || _hasPassphrase == null
                  ? null
                  : _createOrConfigureExport,
              icon: const Icon(Icons.lock_outline),
              label: const Text('Create encrypted export'),
            ),
            if (_exportBusy) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
              const Text(
                'Preparing encrypted export. A large history can take a few minutes.',
              ),
            ],
            const SizedBox(height: 8),
            Text(
              _hasPassphrase == true
                  ? 'Study export passphrase configured'
                  : 'Set a distinct strong passphrase for this participant during supervised enrollment. Record it under the study ID in the institution-approved password manager and confirm researcher recovery before handing over the phone.',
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
              onPressed: _exportBusy ? null : _showResetDialog,
              icon: const Icon(Icons.archive_outlined),
              label: const Text('Archive and reset'),
            ),
            const SizedBox(height: 12),
            const Text(
              'Reset always preserves the encrypted deployment archive. It never deletes study data.',
            ),
            const SizedBox(height: 24),
            Text(
              'Remote study pairing',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            if (_pairingError != null) Text(_pairingError!),
            if (_pairingClient == null)
              const Text(
                'Remote pairing is disabled in this build. Ask your researcher for a study build with remote status sync.',
              )
            else ...<Widget>[
              Text(
                _pairing == null
                    ? 'Not paired. Researcher-supervised setup only.'
                    : _pairing!.deploymentId == enrollment.deploymentId
                    ? 'Pairing saved on this phone. Server access can be revoked in the researcher dashboard.'
                    : 'Stored pairing belongs to another deployment. Contact study support before pairing.',
              ),
              const SizedBox(height: 8),
              const Text(
                'Verify the participant ID and lab date before pairing. After pairing, confirm the dashboard deployment ID matches this phone. '
                'After revocation, issue a fresh code for this same phone. The researcher PIN is local only.',
              ),
              OutlinedButton.icon(
                onPressed:
                    !_pairingLoaded ||
                        _pairingError != null ||
                        (_pairing != null &&
                            _pairing!.deploymentId != enrollment.deploymentId)
                    ? null
                    : _showPairingDialog,
                icon: const Icon(Icons.link),
                label: const Text('Pair or re-pair phone'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _showPairingDialog() async {
    final code = TextEditingController();
    final enrollment = widget.controller.enrollment!;
    String? error;
    var busy = false;
    final route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => PopScope(
          canPop: !busy,
          child: AlertDialog(
            title: const Text('Pair this study phone'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Participant ${enrollment.participantId}\nLab date ${_date(enrollment.labDate)}',
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Enter the one-time code from the researcher dashboard. '
                    'If already paired, revoke the old credential there before issuing a fresh code.',
                  ),
                  TextField(
                    key: const Key('pairing-code'),
                    controller: code,
                    enabled: !busy,
                    autocorrect: false,
                    enableSuggestions: false,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'One-time pairing code',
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
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        setDialogState(() {
                          busy = true;
                          error = null;
                        });
                        try {
                          final state = await _pairingClient!.pair(
                            code: code.text,
                            enrollment: enrollment,
                          );
                          await widget.controller.refreshStatusSync();
                          if (mounted) setState(() => _pairing = state);
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                        } on Object catch (caught) {
                          if (!dialogContext.mounted) return;
                          setDialogState(() {
                            busy = false;
                            error = caught is PairingException
                                ? caught.message
                                : 'Pairing could not be saved. Check the dashboard and request a fresh code.';
                          });
                        }
                      },
                child: Text(busy ? 'Pairing…' : 'Save pairing'),
              ),
            ],
          ),
        ),
      ),
    );
    await Navigator.of(context).push(route);
    await route.completed;
    code.dispose();
  }

  Future<void> _createOrConfigureExport() async {
    final passphrase = await widget.exportPassphraseStore.loadForDeployment(
      widget.controller.enrollment!.deploymentId,
    );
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
                      : 'Use a distinct strong passphrase for this participant. Back it up under the study ID in the approved institutional password manager and confirm recovery before handing over this phone.',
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
                        await widget.exportPassphraseStore.saveForDeployment(
                          widget.controller.enrollment!.deploymentId,
                          password.text,
                        );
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

  Future<void> _showLabProtocolUpgradeDialog() async {
    final participant = widget.controller.enrollment!.participantId;
    final typedId = TextEditingController();
    final pin = TextEditingController();
    String? error;
    var busy = false;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setDialogState) => AlertDialog(
          title: const Text('Add the new lab-day sequence?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('Participant $participant'),
                const SizedBox(height: 8),
                const Text(
                  'The new order is PSS-10 → first experiment → post-task rating → VAS-F before second experiment → second experiment → VAS-F after. This one-time change preserves study dates, records, and remote pairing. It cannot be applied after the lab session starts.',
                ),
                TextField(
                  key: const Key('lab-upgrade-participant-id'),
                  controller: typedId,
                  decoration: const InputDecoration(
                    labelText: 'Type participant ID',
                  ),
                ),
                TextField(
                  key: const Key('lab-upgrade-pin'),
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
                        await widget.controller.upgradeLabProtocol();
                        if (!mounted || !dialogContext.mounted) return;
                        Navigator.pop(dialogContext);
                        setState(() {});
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'New lab-day sequence enabled; study data and pairing preserved.',
                            ),
                          ),
                        );
                      } on Object {
                        setDialogState(() {
                          busy = false;
                          error =
                              'Upgrade could not be completed. Check that lab day has not started.';
                        });
                      }
                    },
              child: const Text('Enable protocol 1.5 lab sequence'),
            ),
          ],
        ),
      ),
    );
    typedId.dispose();
    pin.dispose();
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
