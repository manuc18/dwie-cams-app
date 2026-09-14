import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../export/study_export_service.dart';
import '../../storage/researcher_authenticator.dart';
import '../../storage/export_passphrase_store.dart';
import 'researcher_screen.dart';

final class ResearcherGateScreen extends StatefulWidget {
  const ResearcherGateScreen({
    required this.controller,
    required this.authenticator,
    required this.exportPassphraseStore,
    required this.exportService,
    super.key,
  });

  final AppController controller;
  final ResearcherAuthenticator authenticator;
  final ExportPassphraseStore exportPassphraseStore;
  final StudyExporter exportService;

  @override
  State<ResearcherGateScreen> createState() => _ResearcherGateScreenState();
}

final class _ResearcherGateScreenState extends State<ResearcherGateScreen> {
  final _pin = TextEditingController();
  final _confirmation = TextEditingController();
  bool? _hasPin;
  var _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final hasPin = await widget.authenticator.hasPin();
    if (mounted) setState(() => _hasPin = hasPin);
  }

  @override
  void dispose() {
    _pin.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Researcher access')),
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: _hasPin == null
                ? const CircularProgressIndicator()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Icon(
                        Icons.admin_panel_settings_outlined,
                        size: 52,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(height: 18),
                      Text(
                        _hasPin!
                            ? 'Enter researcher PIN'
                            : 'Set researcher PIN',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _hasPin!
                            ? 'This area contains export and deployment controls.'
                            : 'Create a six-digit PIN for authorized study staff on this device.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      TextField(
                        key: Key(_hasPin! ? 'researcher-pin' : 'new-pin'),
                        controller: _pin,
                        obscureText: true,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        decoration: const InputDecoration(
                          labelText: 'Six-digit PIN',
                        ),
                      ),
                      if (!_hasPin!) ...<Widget>[
                        const SizedBox(height: 8),
                        TextField(
                          key: const Key('confirm-pin'),
                          controller: _confirmation,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          decoration: const InputDecoration(
                            labelText: 'Confirm PIN',
                          ),
                        ),
                      ],
                      if (_error != null) ...<Widget>[
                        const SizedBox(height: 8),
                        Text(
                          _error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _busy ? null : _continue,
                        child: Text(_hasPin! ? 'Unlock' : 'Set PIN'),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    ),
  );

  Future<void> _continue() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_hasPin!) {
        final valid = await widget.authenticator.authenticate(_pin.text);
        if (!valid) {
          setState(() => _error = 'Incorrect PIN');
          return;
        }
      } else {
        await widget.authenticator.setPin(_pin.text, _confirmation.text);
      }
      if (!mounted) return;
      await Navigator.of(context).pushReplacement<void, void>(
        MaterialPageRoute<void>(
          builder: (_) => ResearcherScreen(
            controller: widget.controller,
            authenticator: widget.authenticator,
            exportPassphraseStore: widget.exportPassphraseStore,
            exportService: widget.exportService,
          ),
        ),
      );
    } on InvalidPinFormatException {
      setState(() => _error = 'Enter exactly six digits');
    } on PinConfirmationException {
      setState(() => _error = 'PINs do not match');
    } on ResearcherLockedException catch (error) {
      setState(() => _error = 'Locked until ${error.until.toLocal()}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
