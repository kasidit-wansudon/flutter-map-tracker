import 'package:fake_async/fake_async.dart';
import 'package:flutter_map_tracker/tracking/location.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

import 'fakes.dart';

void main() {
  late FakeGps gps;
  setUp(() => GeolocatorPlatform.instance = gps = FakeGps());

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
