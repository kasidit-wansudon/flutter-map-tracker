import 'package:latlong2/latlong.dart';

/// One position from the GPS, with its uncertainty: the phone is with a
/// probability of 68 % less than [accuracy] metres away from [point].
class Fix {
  const Fix(this.point, {required this.accuracy, required this.time});

  /// Returns null unless [json] is a place on earth.
  static Fix? fromJson(Object? json) => switch (json) {
    {
      'lat': final num lat,
      'lng': final num lng,
      'acc': final num accuracy,
      't': final int time,
    }
        when lat.abs() <= 90 &&
            lng.abs() <= 180 &&
            accuracy >= 0 &&
            accuracy.isFinite &&
            time.abs() <= 8640000000000000 =>
      Fix(
        LatLng(lat.toDouble(), lng.toDouble()),
        accuracy: accuracy.toDouble(),
        time: DateTime.fromMillisecondsSinceEpoch(time),
      ),
    _ => null,
  };

  final LatLng point;
  final double accuracy;
  final DateTime time;

  Map<String, Object> toJson() => {
    'lat': point.latitude,
    'lng': point.longitude,
    'acc': accuracy,
    't': time.millisecondsSinceEpoch,
  };
}

// latlong2 rounds to whole metres unless told otherwise. Over a route of a
// thousand short steps that alone is wrong by hundreds of metres.
const _distance = Distance(roundResult: false);

double metresBetween(LatLng a, LatLng b) => _distance(a, b);
