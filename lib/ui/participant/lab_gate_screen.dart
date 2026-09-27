import 'package:flutter/material.dart';

import '../../storage/researcher_authenticator.dart';

final class LabGateScreen extends StatefulWidget {
  const LabGateScreen({
    required this.authenticator,
    required this.onAuthorized,
    this.message = 'Ask the researcher to enter the six-digit PIN.',
    super.key,
  });

  final ResearcherAuthentication authenticator;
  final Future<void> Function() onAuthorized;
  final String message;

  @override
  State<LabGateScreen> createState() => _LabGateScreenState();
}

final class _LabGateScreenState extends State<LabGateScreen> {
  final _pin = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!await widget.authenticator.authenticate(_pin.text)) {
        if (mounted) setState(() => _error = 'PIN not recognized');
        return;
      }
      await widget.onAuthorized();
    } on ResearcherLockedException catch (error) {
      if (mounted) {
        setState(
          () => _error =
              'Researcher access locked until ${error.until.toLocal()}',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: <Widget>[
      const Icon(Icons.lock_outline, size: 48),
      const SizedBox(height: 16),
      Text('Researcher PIN', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 8),
      Text(widget.message),
      const SizedBox(height: 20),
      TextField(
        key: const Key('lab-pin'),
        controller: _pin,
        keyboardType: TextInputType.number,
        obscureText: true,
        maxLength: 6,
        decoration: const InputDecoration(labelText: 'Six-digit PIN'),
      ),
      if (_error != null)
        Text(
          _error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: _busy ? null : _unlock,
        child: const Text('Unlock'),
      ),
    ],
  );
}
