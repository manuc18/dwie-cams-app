import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../sensing/sensing_service.dart';

final class StudyStatusScreen extends StatelessWidget {
  const StudyStatusScreen({required this.controller, super.key});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final schedule = controller.schedule!;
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
          child: ListTile(
            leading: const Icon(Icons.phone_android),
            title: const Text('On-device collection'),
            subtitle: Text(_healthText(controller.collectionHealth.state)),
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
