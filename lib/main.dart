import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';

import 'live/live.dart';
import 'tracking/journal.dart';
import 'tracking/tracker.dart';
import 'ui/map_page.dart';

const _relayUrl = String.fromEnvironment('RELAY_URL');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter('map_tracker');
  final tracker = Tracker(
    await Journal.open(Hive),
    relay: _relayUrl.isEmpty
        ? null
        : Uri.parse(_relayUrl.endsWith('/') ? _relayUrl : '$_relayUrl/'),
  );
  // A shared link: <this page>?follow=<code>
  if (kIsWeb) {
    if (parseCode('${Uri.base}') case final code?) tracker.follow(code);
  }
  runApp(TrackerApp(home: MapPage(tracker)));
}

const ink = Color(0xFF16212C);
const trackColor = Color(0xFFE8590C);
const friendColor = Color(0xFF0B7285);

class TrackerApp extends StatelessWidget {
  const TrackerApp({super.key, required this.home});

  final Widget home;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Map Tracker',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: ink,
        primary: ink,
        secondary: trackColor,
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        width: 340,
      ),
    ),
    home: home,
  );
}
