import 'fix.dart';

enum Verdict {
  /// Unusable. Do not show it, do not draw it.
  dropped,

  /// Real, but no further away than the GPS wobbles by itself.
  still,

  /// A step along the route.
  moved,

  /// The route goes on somewhere else: after a tunnel, a flight, or because
  /// the position before was wrong. What lies between is unknown, so it is
  /// neither drawn nor counted.
  jumped,
}

/// Decides which positions belong to a route.
///
/// A phone on a table reports a new position every second, each a few metres
/// beside the last. Added up that is a kilometre in an hour. And next to high
/// buildings single positions land some streets away.
class FixFilter {
  FixFilter({
    this.worstAccuracy = 50,
    this.topSpeed = 70,
    this.longestGap = const Duration(minutes: 2),
  });

  /// Metres.
  final double worstAccuracy;

  /// Metres per second; 70 is 250 km/h.
  final double topSpeed;
  final Duration longestGap;

  /// This many positions that agree with each other beat the old one.
  static const _majority = 3;

  Fix? _anchor, _latest;
  final _doubted = <Fix>[];

  Verdict add(Fix fix) {
    if (fix.accuracy > worstAccuracy) return Verdict.dropped;
    final anchor = _anchor, latest = _latest;
    if (anchor == null || latest == null) return _accept(fix, Verdict.moved);
    if (!fix.time.isAfter(latest.time)) return Verdict.dropped;

    if (_tooFast(latest, fix)) {
      // Is it this position that is wrong, or the one before? Three in a row
      // that fit together decide. Without this, one wrong position at the
      // start would block the route for good.
      if (_doubted.isNotEmpty && _tooFast(_doubted.last, fix)) _doubted.clear();
      if (_doubted.isEmpty || fix.time.isAfter(_doubted.last.time)) {
        _doubted.add(fix);
      }
      return _doubted.length < _majority
          ? Verdict.dropped
          : _accept(fix, Verdict.jumped);
    }
    _doubted.clear();
    if (fix.time.difference(latest.time) > longestGap) {
      return _accept(fix, Verdict.jumped);
    }
    // Measured from the last step, not from the last position: slow walking is
    // many small moves that do add up.
    _latest = fix;
    final noise = fix.accuracy < 5 ? 5 : fix.accuracy;
    if (metresBetween(anchor.point, fix.point) < noise) return Verdict.still;
    return _accept(fix, Verdict.moved);
  }

  Verdict _accept(Fix fix, Verdict verdict) {
    _anchor = _latest = fix;
    _doubted.clear();
    return verdict;
  }

  bool _tooFast(Fix from, Fix to) {
    final seconds = to.time.difference(from.time).inMilliseconds.abs() / 1000;
    // Both positions may be off by their accuracy without anybody moving.
    final sure =
        metresBetween(from.point, to.point) - from.accuracy - to.accuracy;
    return sure > topSpeed * seconds;
  }
}
