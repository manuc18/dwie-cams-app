import 'package:flutter/material.dart';

final class AboutDataScreen extends StatelessWidget {
  const AboutDataScreen({super.key});

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: <Widget>[
      Text(
        'What this app records',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 12),
      const Text(
        'The study records screen activity, time in broad app-use categories '
        'in periodic intervals, steps or movement, battery and charging state, '
        'connectivity status, collection coverage, and your task answers.',
      ),
      const SizedBox(height: 20),
      Text('What stays private', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      const Text(
        'It does not record names, messages, typed content, contacts, audio, '
        'photos, video, precise location, individual app names, or activity '
        'inside an app. It does not infer or collect sleep.',
      ),
      const SizedBox(height: 20),
      const Card(
        child: ListTile(
          leading: Icon(Icons.lock_outline),
          title: Text('Local and encrypted'),
          subtitle: Text(
            'Study records stay encrypted on this phone, including after transfer. '
            'When enabled, an encrypted final archive is sent after the study ends. '
            'Researcher export remains available for recovery.',
          ),
        ),
      ),
    ],
  );
}
