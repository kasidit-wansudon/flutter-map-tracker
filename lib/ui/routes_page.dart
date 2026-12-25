import 'dart:math';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' hide Path;

import '../main.dart';
import '../tracking/journal.dart';
import '../tracking/tracker.dart';
import 'panel.dart';

/// Finished routes. Returns the points of the one that was tapped.
class RoutesPage extends StatelessWidget {
  const RoutesPage(this.tracker, {super.key});

  final Tracker tracker;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Routes')),
    body: ListenableBuilder(
      listenable: tracker,
      builder: (context, _) {
        final routes = tracker.routes;
        if (routes.isEmpty) {
          return const Center(child: Text('No finished route yet'));
        }
        return ListView.separated(
          padding: const EdgeInsets.all(12),
          itemCount: routes.length,
          separatorBuilder: (_, _) => const Divider(),
          itemBuilder: (_, i) =>
              _RouteRow(tracker, routes[i], key: ValueKey(routes[i].id)),
        );
      },
    ),
  );
}

class _RouteRow extends StatefulWidget {
  const _RouteRow(this.tracker, this.route, {super.key});

  final Tracker tracker;
  final RouteSummary route;

  @override
  State<_RouteRow> createState() => _RouteRowState();
}

class _RouteRowState extends State<_RouteRow> {
  late final _points = widget.tracker.pointsOf(widget.route.id);

  Future<void> _delete() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this route?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (sure == true) await widget.tracker.deleteRoute(widget.route.id);
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    final day = MaterialLocalizations.of(context);
    return ListTile(
      onTap: () async {
        final points = await _points;
        if (context.mounted) Navigator.pop(context, points);
      },
      leading: SizedBox.square(
        dimension: 56,
        child: FutureBuilder(
          future: _points,
          builder: (_, points) =>
              CustomPaint(painter: _Shape(linesOf(points.data ?? []))),
        ),
      ),
      title: Text(
        '${kilometres(route.metres)} in ${clockTime(route.duration)}',
      ),
      subtitle: Text(
        '${day.formatMediumDate(route.startedAt)}, '
        '${TimeOfDay.fromDateTime(route.startedAt).format(context)}',
      ),
      trailing: IconButton(
        tooltip: 'Delete route',
        onPressed: _delete,
        icon: const Icon(Icons.delete_outline),
      ),
    );
  }
}

/// The outline of a route, without a map.
class _Shape extends CustomPainter {
  _Shape(this.lines);

  final List<List<LatLng>> lines;

  @override
  void paint(Canvas canvas, Size size) {
    final points = [for (final line in lines) ...line];
    if (points.isEmpty) return;
    // A degree of longitude gets shorter towards the poles.
    final shrink = cos(points.first.latitude * pi / 180);
    final all = [
      for (final p in points) Offset(p.longitude * shrink, -p.latitude),
    ];
    final left = all.map((p) => p.dx).reduce(min),
        top = all.map((p) => p.dy).reduce(min);
    final width = all.map((p) => p.dx).reduce(max) - left;
    final height = all.map((p) => p.dy).reduce(max) - top;
    final scale = size.shortestSide / max(max(width, height), 1e-9);
    final paint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    for (final line in lines) {
      final path = Path();
      for (final (i, p) in line.indexed) {
        final at =
            (Offset(p.longitude * shrink, -p.latitude) - Offset(left, top)) *
            scale;
        i == 0 ? path.moveTo(at.dx, at.dy) : path.lineTo(at.dx, at.dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_Shape old) => old.lines != lines;
}
