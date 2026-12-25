import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_tracker/live/live.dart';
import 'package:flutter_map_tracker/main.dart';
import 'package:flutter_map_tracker/tracking/fix.dart';
import 'package:flutter_map_tracker/tracking/journal.dart';
import 'package:flutter_map_tracker/tracking/location.dart';
import 'package:flutter_map_tracker/tracking/tracker.dart';
import 'package:flutter_map_tracker/ui/map_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hive_ce/src/hive_impl.dart';

import 'fakes.dart';
import 'walk.dart';

class _BlankTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

void main() {
  late Tracker tracker;
  late StreamController<Fix> gps;
  late FakeGps device;

  /// Not pumpAndSettle: the clock in the panel never settles.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> open(WidgetTester tester, {Uri? relay}) async {
    tester.view
      ..physicalSize = const Size(390, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Boxes in memory. Real files never answer in the fake time of a widget
    // test; tracker_test.dart covers them.
    final hive = HiveImpl();
    for (final name in ['routes', 'fences']) {
      await hive.openBox<Map>(name, bytes: Uint8List(0));
    }
    await hive.openBox<List>('points_0', bytes: Uint8List(0));
    GeolocatorPlatform.instance = device = FakeGps();
    tracker = Tracker(
      await Journal.open(hive),
      relay: relay,
      connect: (_) => DeadChannel(),
    );
    gps = StreamController(sync: true);
    await tester.pumpWidget(
      TrackerApp(home: MapPage(tracker, tiles: _BlankTiles())),
    );
    await tester.pump();
  }

  Finder lines() => find.byWidgetPredicate(
    (w) => w is PolylineLayer && w.polylines.isNotEmpty,
  );

  testWidgets('walk a route, find it in the list, show it again', (
    tester,
  ) async {
    await open(tester);
    tracker.locate(() => gps.stream);
    await tester.tap(find.text('Start route'));
    await settle(tester);
    [at(0), at(10, north: 40), at(20, north: 80)].forEach(gps.add);
    await settle(tester);
    expect(find.text('80 m'), findsOne);
    expect(lines(), findsOne);

    await tester.tap(find.text('End route'));
    await settle(tester);
    expect(lines(), findsNothing);
    await tester.tap(find.text('Routes'));
    await settle(tester);
    await tester.tap(find.textContaining('80 m in'));
    await settle(tester);
    expect(lines(), findsOne);
    expect(find.text('Hide route'), findsOne);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a refused permission is said in words', (tester) async {
    await open(tester);
    tracker.locate(() => Stream.error(LocationProblem.blocked));
    await tester.pump();
    await tester.pump();
    expect(find.text(LocationProblem.blocked.message), findsOne);
    expect(find.text('Start route'), findsOne);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a place made on the map reports the arrival', (tester) async {
    await open(tester);
    await tester.tap(find.text('Places'));
    await settle(tester);
    await tester.tap(find.text('Add the middle of the map'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'Office');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(tracker.fences.single.centre.latitude, closeTo(home.latitude, 1e-4));

    tracker.locate(() => gps.stream);
    [at(0, north: 400), at(60, north: 5)].forEach(gps.add);
    await settle(tester);
    expect(find.text('Arrived at Office'), findsOne);
    expect(find.text('Live'), findsNothing, reason: 'no relay is set up');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('dragging the map stops it from following', (tester) async {
    await open(tester);
    tracker.locate(() => gps.stream);
    gps.add(at(0));
    await settle(tester);
    expect(find.text('Back to me'), findsNothing);
    await tester.drag(find.byType(FlutterMap), const Offset(0, 150));
    await settle(tester);
    expect(find.text('Back to me'), findsOne);
    final centre = MapCamera.of(tester.element(find.byType(TileLayer))).center;
    gps.add(at(10, north: 200));
    await settle(tester);
    expect(MapCamera.of(tester.element(find.byType(TileLayer))).center, centre);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('starting a route turns the GPS on', (tester) async {
    await open(tester);
    await tester.tap(find.text('Start route'));
    await settle(tester);
    expect(device.streams.single.hasListener, isTrue);
    device.streams.single.add(position(13.73, accuracy: 180));
    await settle(tester);
    expect(find.textContaining('Only accurate to 180 m'), findsOne);
    device.streams.single.add(position(13.73));
    await settle(tester);
    expect(find.text('Accurate to 7 m'), findsOne);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('sharing turns the GPS on, and a code can be followed', (
    tester,
  ) async {
    await open(tester, relay: Uri.parse('ws://relay.test/'));
    await tester.tap(find.text('Live'));
    await settle(tester);
    await tester.tap(find.text('Share my position'));
    await settle(tester);
    expect(device.streams.single.hasListener, isTrue);
    expect(find.text(tracker.sender!.share.code), findsOne);

    await tester.enterText(find.byType(TextField), 'no code');
    await tester.tap(find.text('Follow'));
    await tester.pump();
    expect(find.text('There is no code in this'), findsOne);
    final other = ShareKey().code;
    await tester.enterText(find.byType(TextField), other);
    await tester.tap(find.text('Follow'));
    await settle(tester);
    expect(tracker.follower!.code, other);

    await tester.tap(find.text('Live'));
    await settle(tester);
    await tester.tap(find.text('Stop sharing'));
    await settle(tester);
    expect(tracker.sender, isNull);
    tracker.unfollow();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a phone on its side shows all the buttons', (tester) async {
    await open(tester, relay: Uri.parse('ws://relay.test/'));
    tester.view.physicalSize = const Size(740, 340);
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Demo walk').hitTestable(), findsOne);
    await tester.pumpWidget(const SizedBox());
  });
}
