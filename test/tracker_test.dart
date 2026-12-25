import 'dart:async';
import 'dart:io';

import 'package:flutter_map_tracker/live/live.dart';
import 'package:flutter_map_tracker/tracking/fix.dart';
import 'package:flutter_map_tracker/tracking/journal.dart';
import 'package:flutter_map_tracker/tracking/location.dart';
import 'package:flutter_map_tracker/tracking/tracker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:hive_ce/src/hive_impl.dart';

import '../bin/live_relay.dart';
import 'fakes.dart';
import 'walk.dart';

void main() {
  late Directory folder;
  late HiveInterface hive;
  late Journal journal;
  late StreamController<Fix> gps;
  late Tracker tracker;
  var now = noon;

  Future<void> openApp() async {
    hive = HiveImpl()..init(folder.path);
    journal = await Journal.open(hive);
    gps = StreamController(sync: true);
    tracker = Tracker(journal, clock: () => now);
  }

  setUp(() async {
    now = noon;
    folder = await Directory.systemTemp.createTemp('map_tracker');
    await openApp();
  });
  tearDown(() async {
    await tracker.written;
    await hive.close();
    await folder.delete(recursive: true);
  });

  test('a route: length, time, and the gap that is not counted', () async {
    tracker.locate(() => gps.stream);
    await tracker.startRoute();
    [at(0), at(10, north: 20), at(20, north: 40)].forEach(gps.add);
    gps.add(at(21, north: 40, east: 3)); // wobble
    [at(400, north: 900), at(410, north: 930)].forEach(gps.add); // tunnel
    expect(tracker.metres, closeTo(70, 0.5));
    now = noon.add(const Duration(minutes: 8));
    await tracker.endRoute();

    final route = tracker.routes.single;
    expect(route.metres, closeTo(70, 0.5));
    expect(route.duration, const Duration(minutes: 8));
    final lines = linesOf(await tracker.pointsOf(route.id));
    expect(lines.map((line) => line.length), [3, 2]);
  });

  test(
    'ending at once does not lose points that are still being written',
    () async {
      tracker.locate(() => gps.stream);
      await tracker.startRoute();
      for (var s = 0; s < 200; s++) {
        gps.add(at(s, north: s * 6.0));
      }
      await tracker.endRoute();
      final points = await tracker.pointsOf(tracker.routes.single.id);
      expect(points, hasLength(200));
      expect(points.last.fix.time, at(199).time);
      expect(points.last.fix.accuracy, 5);
    },
  );

  test('short steps are not rounded', () async {
    tracker.locate(() => gps.stream);
    await tracker.startRoute();
    for (var i = 0; i <= 100; i++) {
      gps.add(at(i * 5, north: i * 5.4));
    }
    expect(tracker.metres, closeTo(540, 1));
  });

  test(
    'after a crash the route can go on, without a line over the gap',
    () async {
      tracker.locate(() => gps.stream);
      await tracker.startRoute();
      [at(0), at(10, north: 20)].forEach(gps.add);
      await pumpEventQueue();
      await hive.close(); // the app is gone, nobody pressed "End route"

      await openApp();
      expect(tracker.routes, isEmpty);
      expect(tracker.unfinished!.startedAt, noon);
      await tracker.continueUnfinished();
      expect(tracker.metres, closeTo(20, 0.1));
      tracker.locate(() => gps.stream);
      [at(60, north: 500), at(70, north: 520)].forEach(gps.add);
      now = noon.add(const Duration(seconds: 70));
      await tracker.endRoute();
      expect(tracker.routes.single.metres, closeTo(40, 0.2));
    },
  );

  test('or it ends at its last point', () async {
    tracker.locate(() => gps.stream);
    await tracker.startRoute();
    [at(0), at(10, north: 20)].forEach(gps.add);
    await tracker.written;
    await hive.close();

    now = noon.add(const Duration(days: 1));
    await openApp();
    await tracker.closeUnfinished();
    expect(tracker.unfinished, isNull);
    expect(tracker.routes.single.duration, const Duration(seconds: 10));
  });

  test('a route without a step leaves nothing behind', () async {
    tracker.locate(() => gps.stream);
    gps.add(at(0));
    await tracker.startRoute();
    await tracker.endRoute();
    expect(tracker.routes, isEmpty);
    expect(Journal.open(hive).then((j) => j.unfinished), completion(isNull));
  });

  test('two taps on start make one route', () async {
    await Future.wait([tracker.startRoute(), tracker.startRoute()]);
    expect(hive.box<Map>('routes').length, 1);
  });

  test('losing the permission during a route keeps the route', () async {
    tracker.locate(() => gps.stream);
    await tracker.startRoute();
    [at(0), at(10, north: 20)].forEach(gps.add);
    gps.addError(LocationProblem.denied);
    expect(tracker.problem, LocationProblem.denied);
    expect(tracker.locating, isFalse);
    expect(tracker.recording, isTrue);

    final again = StreamController<Fix>(sync: true);
    tracker.locate(() => again.stream);
    expect(tracker.problem, isNull);
    [at(50, north: 300), at(60, north: 320)].forEach(again.add);
    expect(tracker.metres, closeTo(40, 0.2));
  });

  test('a route does not start at a place from long ago', () async {
    tracker.locate(() => gps.stream);
    gps.add(at(0));
    gps.addError(LocationProblem.switchedOff);

    // Hours and 20 km later, as the button on the panel does it.
    final later = StreamController<Fix>(sync: true);
    tracker.locate(() => later.stream);
    await tracker.startRoute();
    expect(tracker.track, isEmpty);
    later.add(at(9000, north: 20000));
    later.add(at(9010, north: 20020));
    expect(tracker.metres, closeTo(20, 0.1));
  });

  test(
    'one shares, another follows, and the next time it is a new code',
    () async {
      final relay = await LiveRelay.start(InternetAddress.loopbackIPv4, 0);
      final uri = Uri.parse('ws://127.0.0.1:${relay.port}/');
      final ann = Tracker(journal, relay: uri),
          bob = Tracker(journal, relay: uri);
      addTearDown(() async {
        ann.dispose();
        bob.dispose();
        await relay.close();
      });

      ann
        ..locate(() => gps.stream)
        ..share();
      final code = ann.sender!.share.code;
      ann.share(); // a second tap
      expect(ann.sender!.share.code, code);
      bob.follow(code);
      final follower = bob.follower!;
      gps.add(at(0));
      await until(follower.position, (fix) => fix?.time == at(0).time);
      gps.add(at(10, north: 20));
      await until(follower.position, (fix) => fix?.time == at(10).time);

      ann.stopSharing();
      await until(follower.ended, (ended) => ended);
      ann.share();
      expect(ann.sender!.share.code, isNot(code));
      ann.stopSharing();

      // Following somebody else hangs up on the first one.
      final first = ShareKey().code, second = ShareKey().code;
      bob.follow(first);
      await until(bob.follower!.online, (online) => online);
      bob.follow(second);
      await until(bob.follower!.online, (online) => online);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(relay.shares, 1);
    },
  );

  test('places survive a restart and report crossings', () async {
    await tracker.addFence('Office', home, 100);
    await hive.close();
    await openApp();
    final messages = <String>[];
    tracker.crossings.listen(
      (c) => messages.add('${c.entered} ${c.fence.name}'),
    );
    tracker.locate(() => gps.stream);
    [at(0, north: 300), at(60, north: 10)].forEach(gps.add);
    await tracker.removeFence(tracker.fences.single.id);
    gps.add(at(120, north: 300));
    await pumpEventQueue();
    expect(messages, ['true Office']);
  });
}
