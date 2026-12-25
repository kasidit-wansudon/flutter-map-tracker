import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../live/live.dart';
import '../main.dart';
import '../tracking/fences.dart';
import '../tracking/journal.dart';
import '../tracking/location.dart';
import '../tracking/tracker.dart';
import 'panel.dart';
import 'places_dialog.dart';
import 'routes_page.dart';
import 'sharing_dialog.dart';

class MapPage extends StatefulWidget {
  const MapPage(this.tracker, {super.key, this.tiles});

  final Tracker tracker;

  /// For tests, which have no network.
  final TileProvider? tiles;

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  final _map = MapController();
  late final StreamSubscription<Crossing> _crossings;
  late final Listenable _changes;
  List<TrackPoint>? _oldRoute;

  /// The map moves along until somebody drags it.
  bool _centred = true;
  LiveFollower? _shownFollower;

  Tracker get _tracker => widget.tracker;

  @override
  void initState() {
    super.initState();
    _tracker.addListener(_moveAlong);
    _changes = _tracker;
    _crossings = _tracker.crossings.listen(
      (c) => _say('${c.entered ? 'Arrived at' : 'Left'} ${c.fence.name}'),
    );
    _watchFollower();
  }

  @override
  void dispose() {
    _tracker.removeListener(_moveAlong);
    _shownFollower = null;
    _crossings.cancel();
    _map.dispose();
    super.dispose();
  }

  void _moveAlong() {
    if (_shownFollower != _tracker.follower) _watchFollower();
    if (_centred && _tracker.position != null) {
      _map.move(_tracker.position!.point, _map.camera.zoom);
    }
  }

  /// Shows a followed person once; after that the map stays where it is.
  void _watchFollower() {
    final follower = _shownFollower = _tracker.follower;
    if (follower == null) return;
    void show() {
      final fix = follower.position.value;
      if (fix == null) return;
      follower.position.removeListener(show);
      if (_shownFollower != follower) return;
      setState(() => _centred = false);
      _map.move(fix.point, _map.camera.zoom);
    }

    follower.position.addListener(show);
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _addPlace(LatLng centre) async {
    final place = await showDialog<NewPlace>(
      context: context,
      builder: (_) => const PlaceDialog(),
    );
    if (place != null) {
      await _tracker.addFence(place.name, centre, place.radius);
    }
  }

  Future<void> _openRoutes() async {
    final points = await Navigator.of(context).push<List<TrackPoint>>(
      MaterialPageRoute(builder: (_) => RoutesPage(_tracker)),
    );
    if (points == null || !mounted) return;
    setState(() {
      _oldRoute = points;
      _centred = false;
    });
    _map.fitCamera(
      CameraFit.coordinates(
        coordinates: [for (final p in points) p.fix.point],
        padding: const EdgeInsets.fromLTRB(48, 48, 48, 220),
        maxZoom: 17,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ListenableBuilder(
      listenable: _changes,
      builder: (context, _) => Stack(
        children: [
          Positioned.fill(child: _buildMap()),
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: _buildButtons(),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
                child: Panel(_tracker),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildMap() {
    final me = _tracker.position;
    return FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCenter: me?.point ?? const LatLng(13.7306, 100.5418),
        initialZoom: 16,
        maxZoom: 19,
        onPositionChanged: (_, byHand) {
          if (byHand && _centred) setState(() => _centred = false);
        },
        onLongPress: (_, point) => _addPlace(point),
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'dev.kasion.flutter_map_tracker',
          maxNativeZoom: 19,
          tileProvider: widget.tiles,
        ),
        CircleLayer(
          circles: [
            for (final fence in _tracker.fences)
              CircleMarker(
                point: fence.centre,
                radius: fence.radius,
                useRadiusInMeter: true,
                color: ink.withValues(alpha: 0.12),
                borderColor: ink,
                borderStrokeWidth: 1.5,
              ),
            if (me != null)
              CircleMarker(
                point: me.point,
                radius: me.accuracy,
                useRadiusInMeter: true,
                color: trackColor.withValues(alpha: 0.15),
              ),
          ],
        ),
        PolylineLayer(
          polylines: [
            for (final line in linesOf(_oldRoute ?? []))
              Polyline(points: line, strokeWidth: 5, color: friendColor),
            for (final line in linesOf(_tracker.track))
              Polyline(points: line, strokeWidth: 5, color: trackColor),
          ],
        ),
        MarkerLayer(
          markers: [
            for (final fence in _tracker.fences)
              Marker(
                point: fence.centre,
                width: 160,
                child: Center(
                  child: Text(
                    fence.name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            if (me != null)
              Marker(
                point: me.point,
                width: 22,
                height: 22,
                child: const Dot(trackColor),
              ),
          ],
        ),
        if (_tracker.follower case final follower?)
          ValueListenableBuilder(
            valueListenable: follower.position,
            builder: (_, fix, _) => MarkerLayer(
              markers: [
                if (fix != null)
                  Marker(
                    point: fix.point,
                    width: 22,
                    height: 22,
                    child: const Dot(friendColor),
                  ),
              ],
            ),
          ),
        SimpleAttributionLayer.singleLink(text: '© OpenStreetMap contributors'),
      ],
    );
  }

  /// In a second column where the screen is low.
  Widget _buildButtons() => Wrap(
    direction: Axis.vertical,
    spacing: 8,
    runSpacing: 8,
    children: [
      if (!_centred && _tracker.position != null)
        MapButton(
          icon: Icons.my_location,
          label: 'Back to me',
          onPressed: () {
            setState(() => _centred = true);
            _moveAlong();
          },
        ),
      MapButton(icon: Icons.route, label: 'Routes', onPressed: _openRoutes),
      MapButton(
        icon: Icons.add_location_alt_outlined,
        label: 'Places',
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => PlacesDialog(
            _tracker,
            onAdd: () => _addPlace(_map.camera.center),
          ),
        ),
      ),
      if (_tracker.relay != null)
        MapButton(
          icon: Icons.share_location,
          label: 'Live',
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => SharingDialog(_tracker),
          ),
        ),
      if (_oldRoute != null)
        MapButton(
          icon: Icons.layers_clear,
          label: 'Hide route',
          onPressed: () => setState(() => _oldRoute = null),
        ),
      if (!_tracker.locating)
        MapButton(
          icon: Icons.gps_fixed,
          label: 'Find me',
          onPressed: () => _tracker.locate(deviceLocation),
        ),
      if (_tracker.position == null)
        MapButton(
          icon: Icons.directions_walk,
          label: 'Demo walk',
          onPressed: () => _tracker.locate(demoWalk),
        ),
    ],
  );
}

class Dot extends StatelessWidget {
  const Dot(this.color, {super.key});

  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: 3),
      boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black38)],
    ),
  );
}

class MapButton extends StatelessWidget {
  const MapButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    elevation: 2,
    borderRadius: BorderRadius.circular(10),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onPressed,
      child: SizedBox(
        width: 76,
        height: 56,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: ink),
            Text(label, style: const TextStyle(fontSize: 11, color: ink)),
          ],
        ),
      ),
    ),
  );
}
