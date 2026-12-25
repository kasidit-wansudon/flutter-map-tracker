import 'dart:math';

import 'package:flutter_map_tracker/tracking/fences.dart';
import 'package:flutter_map_tracker/tracking/fix_filter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'walk.dart';

void main() {
  group('FixFilter', () {
    late FixFilter filter;
    setUp(() => filter = FixFilter());

    test('a phone on a table walks nowhere', () {
      final random = Random(1);
      double wobble() => (random.nextDouble() - 0.5) * 6;
      filter.add(at(0));
      for (var s = 1; s < 3600; s++) {
        final verdict = filter.add(
          at(s, north: wobble(), east: wobble(), accuracy: 8),
        );
        expect(verdict, Verdict.still);
      }
    });

    test('very slow walking does add up', () {
      // 0.3 m per second, less than the wobble in every single step
      filter.add(at(0));
      final moved = [
        for (var s = 1; s <= 300; s++)
          if (filter.add(at(s, north: s * 0.3)) == Verdict.moved) s * 0.3,
      ];
      expect(moved.last, greaterThan(84));
    });

    test('one position some streets away is ignored', () {
      filter.add(at(0));
      expect(filter.add(at(1, north: 900)), Verdict.dropped);
      expect(filter.add(at(2, north: 10)), Verdict.moved);
    });

    test('a wrong first position does not block the route', () {
      filter.add(at(0, north: 5000));
      expect(
        [for (var s = 1; s <= 4; s++) filter.add(at(s, north: s * 6.0))],
        [Verdict.dropped, Verdict.dropped, Verdict.jumped, Verdict.moved],
      );
    });

    test('three wrong positions that do not agree convince nobody', () {
      filter.add(at(0));
      for (var s = 1; s <= 6; s++) {
        expect(
          filter.add(at(s, north: s.isEven ? 4000 : -4000)),
          Verdict.dropped,
        );
      }
    });

    test('after a tunnel the route starts again', () {
      filter.add(at(0));
      expect(filter.add(at(121, north: 1500)), Verdict.jumped);
      expect(filter.add(at(122, north: 1510)), Verdict.moved);
    });

    test('vague, late and repeated positions are useless', () {
      filter.add(at(10));
      expect(filter.add(at(11, north: 20, accuracy: 51)), Verdict.dropped);
      expect(filter.add(at(9, north: 20)), Verdict.dropped);
      expect(filter.add(at(10, north: 20)), Verdict.dropped);
    });

    test('uncertainty is not speed', () {
      filter.add(at(0, accuracy: 45));
      expect(filter.add(at(1, north: 120, accuracy: 45)), Verdict.moved);
    });
  });

  group('FenceWatch', () {
    const office = Fence(id: 1, name: 'Office', centre: home, radius: 100);
    late FenceWatch watch;
    setUp(() => watch = FenceWatch());

    List<bool> walk(
      List<double> distances, {
      double accuracy = 5,
      Fence fence = office,
    }) => [
      for (final (s, d) in distances.indexed)
        for (final c in watch.check([
          fence,
        ], at(s, north: d, accuracy: accuracy)))
          c.entered,
    ];

    test('in and out, once each', () {
      expect(walk([300, 200, 50, 0, 50, 200, 300]), [true, false]);
    });

    test('standing on the edge is silent', () {
      expect(walk([300, 95, 105, 98, 109, 91, 100]), isEmpty);
      expect(walk([80, 95, 105, 98, 109, 100]), [true]);
    });

    test('a vague position decides nothing', () {
      walk([300]);
      expect(walk([60], accuracy: 45), isEmpty);
      expect(walk([50], accuracy: 45), [true]);
      expect(walk([140], accuracy: 45), isEmpty);
    });

    test('where somebody is at the start is no news', () {
      expect(walk([0, 10]), isEmpty);
      expect(walk([300]), [false]);
    });

    test('a small place can be entered with a bad GPS', () {
      const kiosk = Fence(id: 2, name: 'Kiosk', centre: home, radius: 50);
      expect(walk([300, 5], accuracy: 50, fence: kiosk), [true]);
    });

    test('places do not mix', () {
      const far = Fence(id: 3, name: 'Far', centre: home, radius: 1000);
      watch.check([office, far], at(0, north: 2000));
      final crossings = watch.check([office, far], at(1, north: 500));
      expect(crossings.map((c) => c.fence.name), ['Far']);
    });
  });
}
