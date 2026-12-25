import 'package:flutter_map_tracker/tracking/fix.dart';
import 'package:latlong2/latlong.dart';

const home = LatLng(13.7306, 100.5418);
final noon = DateTime(2026, 12, 25, 12);

/// A position [north] and [east] metres from home, [second]s after noon.
Fix at(num second, {double north = 0, double east = 0, double accuracy = 5}) {
  const distance = Distance(roundResult: false);
  final point = distance.offset(distance.offset(home, north, 0), east, 90);
  return Fix(
    point,
    accuracy: accuracy,
    time: noon.add(Duration(milliseconds: (second * 1000).round())),
  );
}
