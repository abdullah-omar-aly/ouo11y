import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:ouo11y_flutter/ouo11y_flutter.dart';

// The local stack's dev project (deploy/compose/.env.example; the token is public by design).
// Override at build time, for example on a phone:
//   flutter run --dart-define=OUO_ENDPOINT=http://192.168.1.20:4318
const _endpoint = String.fromEnvironment('OUO_ENDPOINT');
const _projectId = String.fromEnvironment(
  'OUO_PROJECT_ID',
  defaultValue: 'demo',
);
const _projectToken = String.fromEnvironment(
  'OUO_PROJECT_TOKEN',
  defaultValue: 'pt_dev_demo_0000000000000000',
);
const _environment = String.fromEnvironment('OUO_ENV', defaultValue: 'local');

void main() {
  Ouo.init(
    // The iOS simulator shares the Mac's localhost; the Android emulator reaches it at 10.0.2.2.
    endpoint: _endpoint.isNotEmpty
        ? _endpoint
        : Platform.isAndroid
        ? 'http://10.0.2.2:4318'
        : 'http://localhost:4318',
    projectId: _projectId,
    projectToken: _projectToken,
    serviceName: 'flutter-example',
    serviceVersion: '1.0.0',
    environment: _environment,
    debug: kDebugMode,
  );
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(title: 'ouo11y_flutter example', home: HomePage());
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _sent = 0;

  void _sendEvent() {
    setState(() => _sent++);
    Ouo.recordEvent(
      'button.tapped',
      attributes: {'button': 'send', 'count': _sent},
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('ouo11y_flutter example')),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            const Text('Session'),
            // Null before init, and while no session is valid (the next touch starts one).
            SelectableText(Ouo.getSessionId() ?? 'no session'),
            Text('Events sent: $_sent'),
            FilledButton(
              key: const Key('send-event'),
              onPressed: _sendEvent,
              child: const Text('Send event'),
            ),
            TextButton(
              key: const Key('restart-session'),
              // Ends the session (reason manual) and starts the next, linked to it.
              onPressed: () => setState(Ouo.restartSession),
              child: const Text('Restart session'),
            ),
          ],
        ),
      ),
    );
  }
}
