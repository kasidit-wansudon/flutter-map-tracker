import 'package:hive_ce/hive_ce.dart';
import 'package:latlong2/latlong.dart';

import 'fences.dart';
import 'fix.dart';

class TrackPoint {
  const TrackPoint(this.fix, {required this.startsSegment});

  final Fix fix;

  /// True for the first point and after a gap: no line leads here.
  final bool startsSegment;
}

class RouteSummary {
  const RouteSummary({
    required this.id,
    required this.startedAt,
    required this.endedAt,
    required this.metres,
  });

  final int id;
  final DateTime startedAt;
  final DateTime? endedAt;
  final double metres;

  Duration get duration => (endedAt ?? startedAt).difference(startedAt);
}

/// Routes and places on this device, in Hive boxes.
///
/// Every point is written the moment it arrives, into a box of its own route.
/// If the phone kills the app, the route is there up to the last point and
/// [unfinished] finds it.
class Journal {
  Journal._(this._hive, this._routes, this._fences);

  static Future<Journal> open(HiveInterface hive) async => Journal._(
    hive,
    await hive.openBox<Map>('routes'),
    await hive.openBox<Map>('fences'),
  );

  final HiveInterface _hive;
  final Box<Map> _routes, _fences;

  Future<Box<List>> _points(int routeId) => _hive.openBox('points_$routeId');

  Future<int> begin(DateTime now) => _routes.add({'start': _millis(now)});

  Future<void> append(int routeId, TrackPoint point) async {
    final TrackPoint(:fix, :startsSegment) = point;
    await (await _points(routeId)).add([
      fix.point.latitude,
      fix.point.longitude,
      fix.accuracy,
      _millis(fix.time),
      startsSegment,
    ]);
  }

  Future<List<TrackPoint>> points(int routeId) async => [
    for (final p in (await _points(routeId)).values)
      TrackPoint(
        Fix(
          LatLng(p[0] as double, p[1] as double),
          accuracy: p[2] as double,
          time: _time(p[3] as int),
        ),
        startsSegment: p[4] as bool,
      ),
  ];

  /// Closes a route. One that never moved is no route and is removed.
  Future<void> finish(int routeId, {DateTime? at}) async {
    final track = await points(routeId);
    final metres = lengthOf(track);
    if (metres == 0) return delete(routeId);
    final end = at ?? track.last.fix.time;
    await _routes.put(routeId, {
      ..._routes.get(routeId)!,
      'end': _millis(end),
      'metres': metres,
    });
  }

  Future<void> delete(int routeId) async {
    await (await _points(routeId)).deleteFromDisk();
    await _routes.delete(routeId);
  }

  /// Finished routes, the newest first.
  List<RouteSummary> get routes => [
    for (final summary in _all)
      if (summary.endedAt != null) summary,
  ].reversed.toList();

  RouteSummary? get unfinished =>
      _all.where((route) => route.endedAt == null).lastOrNull;

  Iterable<RouteSummary> get _all => _routes.toMap().entries.map(
    (entry) => RouteSummary(
      id: entry.key as int,
      startedAt: _time(entry.value['start'] as int),
      endedAt: switch (entry.value['end']) {
        final int end => _time(end),
        _ => null,
      },
      metres: entry.value['metres'] as double? ?? 0,
    ),
  );

  List<Fence> get fences => [
    for (final MapEntry(:key, :value) in _fences.toMap().entries)
      Fence(
        id: key as int,
        name: value['name'] as String,
        centre: LatLng(value['lat'] as double, value['lng'] as double),
        radius: value['radius'] as double,
      ),
  ];

  Future<void> addFence(String name, LatLng centre, double radius) =>
      _fences.add({
        'name': name,
        'lat': centre.latitude,
        'lng': centre.longitude,
        'radius': radius,
      });

  Future<void> removeFence(int id) => _fences.delete(id);
}

double lengthOf(List<TrackPoint> track) {
  var metres = 0.0;
  for (var i = 1; i < track.length; i++) {
    if (!track[i].startsSegment) {
      metres += metresBetween(track[i - 1].fix.point, track[i].fix.point);
    }
  }
  return metres;
}

/// The lines to draw, one per segment.
List<List<LatLng>> linesOf(List<TrackPoint> track) {
  final lines = <List<LatLng>>[];
  for (final point in track) {
    if (point.startsSegment || lines.isEmpty) lines.add([]);
    lines.last.add(point.fix.point);
  }
  return lines;
}

int _millis(DateTime time) => time.millisecondsSinceEpoch;
DateTime _time(int millis) => DateTime.fromMillisecondsSinceEpoch(millis);
