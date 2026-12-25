import 'dart:math';

import 'package:latlong2/latlong.dart';

import 'fix.dart';

class Fence {
  const Fence({
    required this.id,
    required this.name,
    required this.centre,
    required this.radius,
  });

  final int id;
  final String name;
  final LatLng centre;

  /// Metres.
  final double radius;
}

class Crossing {
  const Crossing(this.fence, this.time, {required this.entered});

  final Fence fence;
  final DateTime time;
  final bool entered;
}

/// Tells when somebody enters or leaves a place, once each time.
///
/// Near the edge a position says inside, outside, inside, while the person
/// stands still. So a change only counts when it is certain: the whole circle
/// of uncertainty has to be on the other side.
class FenceWatch {
  final _inside = <int, bool>{};

  List<Crossing> check(Iterable<Fence> fences, Fix fix) {
    final crossings = <Crossing>[];
    for (final fence in fences) {
      final distance = metresBetween(fence.centre, fix.point);
      // At least 10 m, phones are optimistic. But with a margin as large as
      // the place itself nobody could ever get in.
      final margin = min(max(fix.accuracy, 10), fence.radius / 2);
      final bool now;
      if (distance <= fence.radius - margin) {
        now = true;
      } else if (distance > fence.radius + margin) {
        now = false;
      } else {
        continue; // too close to call
      }
      final before = _inside[fence.id];
      _inside[fence.id] = now;
      // The first answer is where the person already was, not a crossing.
      if (before != null && before != now) {
        crossings.add(Crossing(fence, fix.time, entered: now));
      }
    }
    return crossings;
  }

  void forget(int fenceId) => _inside.remove(fenceId);
}
