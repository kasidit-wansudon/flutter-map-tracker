import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../live/live.dart';
import 'fences.dart';
import 'fix.dart';
import 'fix_filter.dart';
import 'journal.dart';
import 'location.dart';

/// Takes each position to where it is needed: the map, the running route, the
/// places, the followers.
class Tracker extends ChangeNotifier {
  Tracker(
    this._journal, {
    this.relay,
    this._connect = WebSocketChannel.connect,
    this._clock = DateTime.now,
  }) : unfinished = _journal.unfinished,
       fences = _journal.fences;

  final Journal _journal;

  /// Null: sharing is not set up.
  final Uri? relay;
  final Connect _connect;
  final DateTime Function() _clock;

  Fix? position;

  /// Metres, while the positions are not good enough to be used.
  double? tooVague;
  Object? problem;

  /// A route that was running when the app was killed.
  RouteSummary? unfinished;

  DateTime? routeStart;
  List<TrackPoint> track = [];
  double metres = 0;

  List<Fence> fences;
  final _crossings = StreamController<Crossing>.broadcast();
  Stream<Crossing> get crossings => _crossings.stream;

  LiveSender? sender;
  LiveFollower? follower;

  int? _routeId;
  bool _starting = false;
  bool get recording => _routeId != null;

  StreamSubscription<Fix>? _positions;
  bool get locating => _positions != null;

  var _filter = FixFilter();
  final _fenceWatch = FenceWatch();
  bool _gap = true;

  /// Writes run one after the other, so that points keep their order and a
  /// route is not closed before its last point is in.
  Future<void> _writes = Future.value();

  @visibleForTesting
  Future<void> get written => _writes;

  void locate(LocationSource source) {
    _positions?.cancel();
    _filter = FixFilter();
    _gap = true;
    // The old one may be hours old. A route must not start there.
    position = null;
    tooVague = null;
    problem = null;
    _positions = source().listen(
      _onFix,
      onError: (Object error) {
        problem = error;
        _positions?.cancel();
        _positions = null;
        notifyListeners();
      },
      onDone: () {
        _positions = null;
        notifyListeners();
      },
    );
    notifyListeners();
  }

  void _onFix(Fix fix) {
    final verdict = _filter.add(fix);
    if (verdict == Verdict.dropped) {
      if (fix.accuracy > _filter.worstAccuracy) {
        tooVague = fix.accuracy;
        notifyListeners();
      }
      return;
    }
    position = fix;
    tooVague = null;
    if (verdict == Verdict.jumped) _gap = true;
    if (recording && verdict != Verdict.still) _addPoint(fix);
    _fenceWatch.check(fences, fix).forEach(_crossings.add);
    sender?.send(fix);
    notifyListeners();
  }

  void _addPoint(Fix fix) {
    final point = TrackPoint(fix, startsSegment: _gap || track.isEmpty);
    _gap = false;
    if (!point.startsSegment) {
      metres += metresBetween(track.last.fix.point, fix.point);
    }
    track = [...track, point];
    final id = _routeId!;
    _write(() => _journal.append(id, point));
  }

  Future<void> _write(Future<void> Function() job) =>
      _writes = _writes.then((_) => job()).catchError((Object _) {
        problem = 'The route could not be saved on this device.';
        notifyListeners();
      });

  Future<void> startRoute() async {
    if (recording || _starting) return;
    _starting = true;
    final now = _clock();
    try {
      _setRoute(await _journal.begin(now), now, []);
    } finally {
      _starting = false;
    }
    if (position case final fix? when locating) _addPoint(fix);
    notifyListeners();
  }

  Future<void> continueUnfinished() async {
    final route = unfinished;
    if (route == null || recording) return;
    unfinished = null;
    _setRoute(route.id, route.startedAt, await _journal.points(route.id));
    _gap = true;
    notifyListeners();
  }

  Future<void> closeUnfinished() async {
    final route = unfinished;
    if (route == null) return;
    unfinished = null;
    await _write(() => _journal.finish(route.id));
    notifyListeners();
  }

  Future<void> endRoute() async {
    final id = _routeId;
    if (id == null) return;
    final now = _clock();
    _setRoute(null, null, []);
    notifyListeners();
    await _write(() => _journal.finish(id, at: now));
    notifyListeners();
  }

  void _setRoute(int? id, DateTime? start, List<TrackPoint> points) {
    _routeId = id;
    routeStart = start;
    track = points;
    metres = lengthOf(points);
  }

  List<RouteSummary> get routes => _journal.routes;
  Future<List<TrackPoint>> pointsOf(int routeId) => _journal.points(routeId);

  Future<void> deleteRoute(int routeId) async {
    await _write(() => _journal.delete(routeId));
    notifyListeners();
  }

  Future<void> addFence(String name, LatLng centre, double radius) async {
    await _journal.addFence(name, centre, radius);
    fences = _journal.fences;
    notifyListeners();
  }

  Future<void> removeFence(int id) async {
    await _journal.removeFence(id);
    _fenceWatch.forget(id);
    fences = _journal.fences;
    notifyListeners();
  }

  /// A new key each time: who had the old code does not see the next trip.
  void share() {
    if (relay == null || sender != null) return;
    final live = sender = LiveSender(relay!, ShareKey(), connect: _connect);
    if (position case final fix?) live.send(fix);
    notifyListeners();
  }

  void stopSharing() {
    sender?.stop();
    sender = null;
    notifyListeners();
  }

  void follow(String code) {
    if (relay == null) return;
    follower?.dispose();
    follower = LiveFollower(relay!, code, connect: _connect);
    notifyListeners();
  }

  void unfollow() {
    follower?.dispose();
    follower = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _positions?.cancel();
    sender?.stop();
    follower?.dispose();
    _crossings.close();
    super.dispose();
  }
}
