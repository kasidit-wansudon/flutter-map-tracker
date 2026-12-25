import 'dart:async';
import 'dart:math';

import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import 'fix.dart';

/// Where positions come from. The stream runs while somebody listens and fails
/// with a [LocationProblem].
typedef LocationSource = Stream<Fix> Function();

enum LocationProblem implements Exception {
  switchedOff('Location is switched off on this device.'),
  denied('The app may not use your location.'),
  blocked('Location is blocked for this app. Allow it in the settings.');

  const LocationProblem(this.message);

  final String message;
}

/// The GPS of the device, while the app is open.
Stream<Fix> deviceLocation() {
  StreamSubscription<Position>? positions;
  Timer? retry;
  late final StreamController<Fix> fixes;

  Future<void> open() async {
    try {
      await _askPermission();
    } on LocationProblem catch (problem) {
      if (fixes.hasListener) fixes.addError(problem);
      return;
    }
    if (!fixes.hasListener) return; // cancelled while the question was open
    // No distance filter: a person who stands still is news as well, for those
    // who follow, and FixFilter needs to see the wobble.
    positions =
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.best,
          ),
        ).listen(
          (p) => fixes.add(
            Fix(
              LatLng(p.latitude, p.longitude),
              accuracy: p.accuracy,
              time: p.timestamp,
            ),
          ),
          onError: (Object error) {
            positions?.cancel();
            switch (error) {
              case LocationServiceDisabledException():
                fixes.addError(LocationProblem.switchedOff);
              case PermissionDeniedException():
                fixes.addError(LocationProblem.denied);
              default:
                // No signal, in a tunnel for example. That passes.
                retry = Timer(const Duration(seconds: 3), open);
            }
          },
        );
  }

  fixes = StreamController(
    onListen: open,
    onCancel: () {
      retry?.cancel();
      return positions?.cancel();
    },
  );
  return fixes.stream;
}

Future<void> _askPermission() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw LocationProblem.switchedOff;
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.deniedForever) {
    throw LocationProblem.blocked;
  }
  if (permission == LocationPermission.denied) throw LocationProblem.denied;
}

/// A walk round the lake of Lumphini Park in Bangkok, for a computer without
/// GPS. The positions wobble, and every 20th is some streets off.
Stream<Fix> demoWalk() async* {
  const lake = LatLng(13.7306, 100.5418);
  const metresPerDegree = 111320.0;
  final random = Random(7);
  double wobble() => (random.nextDouble() - 0.5) * 8;
  for (var step = 0; ; step++) {
    final angle = step * 5 / 180; // 5 m per step on a radius of 180 m
    final off = step % 20 == 19 ? 900.0 : 0.0;
    final north = sin(angle) * 180 + wobble() + off;
    final east = cos(angle) * 180 + wobble();
    yield Fix(
      LatLng(
        lake.latitude + north / metresPerDegree,
        lake.longitude +
            east / (metresPerDegree * cos(lake.latitude * pi / 180)),
      ),
      accuracy: 6,
      time: DateTime.now(),
    );
    await Future<void>.delayed(const Duration(seconds: 1));
  }
}
