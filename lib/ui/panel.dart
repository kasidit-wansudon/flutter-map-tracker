import 'dart:async';

import 'package:flutter/material.dart';

import '../main.dart';
import '../tracking/location.dart';
import '../tracking/tracker.dart';

String kilometres(double metres) => metres < 1000
    ? '${metres.round()} m'
    : '${(metres / 1000).toStringAsFixed(2)} km';

String clockTime(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.inHours > 0 ? '${d.inHours}:' : ''}'
      '${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
}

/// Distance and time of the running route, and the button for it.
class Panel extends StatefulWidget {
  const Panel(this.tracker, {super.key});

  final Tracker tracker;

  @override
  State<Panel> createState() => _PanelState();
}

class _PanelState extends State<Panel> {
  late final Timer _second = Timer.periodic(
    const Duration(seconds: 1),
    (_) => setState(() {}),
  );

  @override
  void initState() {
    super.initState();
    _second;
  }

  @override
  void dispose() {
    _second.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    if (!widget.tracker.locating) widget.tracker.locate(deviceLocation);
    await widget.tracker.startRoute();
  }

  @override
  Widget build(BuildContext context) {
    final tracker = widget.tracker;
    final fix = tracker.position;
    final age = fix == null ? null : DateTime.now().difference(fix.time);
    final status = switch (tracker) {
      Tracker(problem: final LocationProblem problem) => problem.message,
      Tracker(problem: final problem?) => '$problem',
      Tracker(locating: true, position: null, :final tooVague?) =>
        'Only accurate to ${tooVague.round()} m, that is too vague',
      Tracker(locating: true, position: null) => 'Looking for a position',
      Tracker(locating: true) when age!.inSeconds > 15 =>
        'No signal for ${clockTime(age)}',
      Tracker(locating: true) => 'Accurate to ${fix!.accuracy.round()} m',
      _ => 'Not tracking',
    };
    return Material(
      color: ink,
      borderRadius: BorderRadius.circular(14),
      elevation: 6,
      child: SizedBox(
        width: 340,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: DefaultTextStyle(
            style: const TextStyle(color: Colors.white),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (tracker.unfinished != null)
                  ..._unfinished(tracker)
                else ...[
                  if (tracker.routeStart case final start?)
                    Row(
                      children: [
                        Expanded(child: _Figure(kilometres(tracker.metres))),
                        _Figure(clockTime(DateTime.now().difference(start))),
                      ],
                    ),
                  Text(status),
                  if (tracker.sender case final sender?)
                    ValueListenableBuilder(
                      valueListenable: sender.online,
                      builder: (_, online, _) => Text(
                        online
                            ? 'You are sharing your position'
                            : 'Sharing: no connection, trying again',
                      ),
                    ),
                  if (tracker.follower != null) _FollowerLine(tracker),
                  const SizedBox(height: 12),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: tracker.recording
                          ? Colors.white
                          : trackColor,
                      foregroundColor: tracker.recording ? ink : Colors.white,
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: tracker.recording ? tracker.endRoute : _start,
                    child: Text(
                      tracker.recording ? 'End route' : 'Start route',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _unfinished(Tracker tracker) => [
    const Text('The app was closed during a route.'),
    const SizedBox(height: 12),
    Row(
      spacing: 8,
      children: [
        Expanded(
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
            onPressed: tracker.closeUnfinished,
            child: const Text('End it there'),
          ),
        ),
        Expanded(
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: trackColor),
            onPressed: () async {
              if (!tracker.locating) tracker.locate(deviceLocation);
              await tracker.continueUnfinished();
            },
            child: const Text('Go on'),
          ),
        ),
      ],
    ),
  ];
}

class _Figure extends StatelessWidget {
  const _Figure(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: 32,
      fontWeight: FontWeight.w600,
      fontFeatures: [FontFeature.tabularFigures()],
    ),
  );
}

class _FollowerLine extends StatelessWidget {
  const _FollowerLine(this.tracker);

  final Tracker tracker;

  @override
  Widget build(BuildContext context) {
    final follower = tracker.follower!;
    return ListenableBuilder(
      listenable: Listenable.merge([
        follower.position,
        follower.ended,
        follower.online,
      ]),
      builder: (_, _) {
        final fix = follower.position.value;
        final age = fix == null ? null : DateTime.now().difference(fix.time);
        final text = switch (follower) {
          _ when follower.ended.value => 'The other person stopped sharing',
          _ when !follower.online.value =>
            'Following: no connection, trying again',
          _ when age == null => 'Following: no position yet',
          _ when age.inSeconds < 5 => 'Following: position is live',
          _ => 'Following: position is ${clockTime(age)} old',
        };
        return Row(
          children: [
            Expanded(child: Text(text)),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              onPressed: tracker.unfollow,
              child: const Text('Stop'),
            ),
          ],
        );
      },
    );
  }
}
