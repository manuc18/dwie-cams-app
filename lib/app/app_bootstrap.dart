import 'dart:async';

import 'package:flutter/material.dart';

import '../storage/secure_key_store.dart';
import 'app_runtime.dart';
import 'dwie_app.dart';
import 'theme.dart';

final class AppBootstrap extends StatefulWidget {
  const AppBootstrap({
    required this.loader,
    this.taskPreviewBuilder,
    super.key,
  });

  final AppRuntimeLoader loader;
  final TaskPreviewBuilder? taskPreviewBuilder;

  @override
  State<AppBootstrap> createState() => _AppBootstrapState();
}

final class _AppBootstrapState extends State<AppBootstrap> {
  AppRuntime? _runtime;
  Object? _error;
  var _attempt = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final attempt = ++_attempt;
    setState(() {
      _error = null;
    });
    try {
      final runtime = await widget.loader();
      if (!mounted || attempt != _attempt) {
        unawaited(runtime.shutdown());
        return;
      }
      setState(() {
        _runtime = runtime;
      });
    } on Object catch (error) {
      if (!mounted || attempt != _attempt) {
        return;
      }
      setState(() {
        _error = error;
      });
    }
  }

  @override
  void dispose() {
    final runtime = _runtime;
    if (runtime != null) {
      unawaited(runtime.shutdown());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final runtime = _runtime;
    if (runtime != null) {
      return DwieApp(
        controller: runtime.controller,
        researcherAuthenticator: runtime.researcherAuthenticator,
        exportPassphraseStore: runtime.exportPassphraseStore,
        exportService: runtime.exportService,
        taskPreviewBuilder: widget.taskPreviewBuilder,
      );
    }
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'DWIE Study',
      theme: DwieTheme.light,
      home: _error == null
          ? const _StartupScreen()
          : _StartupErrorScreen(
              recoveryCode: _recoveryCode(_error!),
              onRetry: _load,
            ),
    );
  }
}

final class _StartupScreen extends StatelessWidget {
  const _StartupScreen();

  @override
  Widget build(BuildContext context) => const Scaffold(
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.favorite_outline, size: 56),
              SizedBox(height: 28),
              CircularProgressIndicator(),
              SizedBox(height: 24),
              Text(
                'Preparing your study',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 8),
              Text(
                'Securely restoring your participant data…',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

final class _StartupErrorScreen extends StatelessWidget {
  const _StartupErrorScreen({
    required this.recoveryCode,
    required this.onRetry,
  });

  final String recoveryCode;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.sync_problem,
                size: 56,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: 20),
              Text(
                'DWIE Study could not start',
                style: Theme.of(context).textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              const Text(
                'Your saved study data has not been removed. Please try again.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text('Recovery code: $recoveryCode', textAlign: TextAlign.center),
              const SizedBox(height: 24),
              FilledButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ),
        ),
      ),
    ),
  );
}

String _recoveryCode(Object error) => switch (error) {
  DatabaseKeyUnavailableException() => DatabaseKeyUnavailableException.code,
  _ => 'startup_failed',
};
