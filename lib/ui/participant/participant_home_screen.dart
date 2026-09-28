import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../export/study_export_service.dart';
import '../../storage/researcher_authenticator.dart';
import '../../storage/export_passphrase_store.dart';
import '../researcher/researcher_gate_screen.dart';
import 'about_data_screen.dart';
import 'help_screen.dart';
import 'study_status_screen.dart';
import 'task_preview_screen.dart';
import 'today_screen.dart';

final class ParticipantHomeScreen extends StatefulWidget {
  const ParticipantHomeScreen({
    required this.controller,
    this.researcherAuthenticator,
    this.exportPassphraseStore,
    this.exportService,
    this.enableTaskPreview = kDebugMode,
    super.key,
  });

  final AppController controller;
  final ResearcherAuthenticator? researcherAuthenticator;
  final ExportPassphraseStore? exportPassphraseStore;
  final StudyExporter? exportService;
  final bool enableTaskPreview;

  @override
  State<ParticipantHomeScreen> createState() => _ParticipantHomeScreenState();
}

final class _ParticipantHomeScreenState extends State<ParticipantHomeScreen>
    with WidgetsBindingObserver {
  var _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.controller.onAppResumed());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      TodayScreen(
        controller: widget.controller,
        researcherAuthenticator: widget.researcherAuthenticator,
      ),
      StudyStatusScreen(controller: widget.controller),
      const AboutDataScreen(),
      HelpScreen(
        controller: widget.controller,
        onTaskPreview: widget.enableTaskPreview
            ? () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      TaskPreviewScreen(controller: widget.controller),
                ),
              )
            : null,
        onResearcherAccess:
            widget.researcherAuthenticator == null ||
                widget.exportService == null ||
                widget.exportPassphraseStore == null
            ? null
            : () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => ResearcherGateScreen(
                    controller: widget.controller,
                    authenticator: widget.researcherAuthenticator!,
                    exportPassphraseStore: widget.exportPassphraseStore!,
                    exportService: widget.exportService!,
                  ),
                ),
              ),
      ),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(_titles[_index])),
      body: SafeArea(child: pages[_index]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (int value) => setState(() => _index = value),
        destinations: const <NavigationDestination>[
          NavigationDestination(
            icon: Icon(Icons.today_outlined),
            selectedIcon: Icon(Icons.today),
            label: 'Today',
          ),
          NavigationDestination(
            icon: Icon(Icons.timeline_outlined),
            selectedIcon: Icon(Icons.timeline),
            label: 'Status',
          ),
          NavigationDestination(
            icon: Icon(Icons.shield_outlined),
            selectedIcon: Icon(Icons.shield),
            label: 'My data',
          ),
          NavigationDestination(
            icon: Icon(Icons.help_outline),
            selectedIcon: Icon(Icons.help),
            label: 'Help',
          ),
        ],
      ),
    );
  }
}

const _titles = <String>['Today', 'Study status', 'My data', 'Help'];
