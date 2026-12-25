import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_map_tracker/tracking/location.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakeGps extends GeolocatorPlatform with MockPlatformInterfaceMixin {
  bool enabled = true;
  var permission = LocationPermission.whileInUse;
  var answer = LocationPermission.whileInUse;
  int questions = 0;
  final streams = <StreamController<Position>>[];

  @override
  Future<bool> isLocationServiceEnabled() async => enabled;
  @override
  Future<LocationPermission> checkPermission() async => permission;
  @override
  Future<LocationPermission> requestPermission() async {
    questions++;
    return permission = answer;
  }

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    streams.add(StreamController());
    return streams.last.stream;
  }
}

void main() {
  late _FakeGps gps;
  setUp(() => GeolocatorPlatform.instance = gps = _FakeGps());

  Position position(double latitude) => Position(
    latitude: latitude,
    longitude: 100,
    timestamp: DateTime(2026, 12, 25),
    accuracy: 7,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );

  test('asks once, and says what is wrong', () async {
    gps.enabled = false;
    await expectLater(
      deviceLocation(),
      emitsError(LocationProblem.switchedOff),
    );
    gps
      ..enabled = true
      ..permission = LocationPermission.denied
      ..answer = LocationPermission.denied;
    await expectLater(deviceLocation(), emitsError(LocationProblem.denied));
    gps.answer = LocationPermission.deniedForever;
    await expectLater(deviceLocation(), emitsError(LocationProblem.blocked));
    expect(gps.questions, 2);
    await expectLater(deviceLocation(), emitsError(LocationProblem.blocked));
    expect(gps.questions, 2);
    expect(gps.streams, isEmpty);
  });

  test('a lost signal is not the end, a lost permission is', () {
    fakeAsync((async) {
      final got = <Object>[];
      deviceLocation().listen(
        (fix) => got.add(fix.point.latitude),
        onError: got.add,
      );
      async.flushMicrotasks();
      gps.streams.last.add(position(1));
      gps.streams.last.addError(const PositionUpdateException('no signal'));
      async.elapse(const Duration(seconds: 3));
      expect(gps.streams, hasLength(2));
      expect(gps.streams.first.hasListener, isFalse);
      gps.streams.last.add(position(2));
      async.flushMicrotasks();
      expect(got, [1.0, 2.0]);

      gps.streams.last.addError(const PermissionDeniedException('revoked'));
      async.elapse(const Duration(minutes: 1));
      expect(got.last, LocationProblem.denied);
      expect(gps.streams, hasLength(2));
    });
  });

  test('cancelling turns the GPS off, also between two tries', () {
    fakeAsync((async) {
      final listening = deviceLocation().listen((_) {});
      async.flushMicrotasks();
      gps.streams.last.addError(const PositionUpdateException('no signal'));
      async.flushMicrotasks();
      listening.cancel();
      async.elapse(const Duration(minutes: 1));
      expect(gps.streams, hasLength(1));

      final again = deviceLocation().listen((_) {});
      async.flushMicrotasks();
      expect(gps.streams.last.hasListener, isTrue);
      again.cancel();
      async.flushMicrotasks();
      expect(gps.streams.last.hasListener, isFalse);
    });
  });
}
