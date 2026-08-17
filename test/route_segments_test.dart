import 'package:car_tracker/core/location/route_segments.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime t0 = DateTime.utc(2026, 8, 17, 9, 0, 0);

LocationPoint at({required int second, required double north}) {
  return LocationPoint(
    latitude: north / 111190.0,
    longitude: 0,
    altitude: 10,
    speed: 12,
    bearing: 0,
    accuracy: 5,
    timestamp: t0.add(Duration(seconds: second)),
  );
}

void main() {
  group('what counts as a gap', () {
    test('an ordinary one-second step does not', () {
      expect(
        RouteGap.isGap(at(second: 0, north: 0), at(second: 1, north: 15)),
        isFalse,
      );
    });

    test('a long wait in the same place does not', () {
      // Parked for half an hour. No accepted points in between, and joining
      // the two is correct: the vehicle really did stay there.
      expect(
        RouteGap.isGap(at(second: 0, north: 0), at(second: 1800, north: 4)),
        isFalse,
      );
    });

    test('a long silence with real displacement does', () {
      // Two minutes and two kilometres: the path between is unknown.
      expect(
        RouteGap.isGap(at(second: 0, north: 0), at(second: 120, north: 2000)),
        isTrue,
      );
    });

    test('a short hop at speed does not, however far it goes', () {
      // 30 seconds of motorway is a long way, but it was continuously
      // observed either side, so nothing is unknown.
      expect(
        RouteGap.isGap(at(second: 0, north: 0), at(second: 30, north: 1000)),
        isFalse,
      );
    });

    test('displacement just under the threshold does not', () {
      expect(
        RouteGap.isGap(at(second: 0, north: 0), at(second: 300, north: 200)),
        isFalse,
      );
    });
  });

  group('splitting a route', () {
    test('a continuous route stays one segment', () {
      final segments = splitRouteAtGaps([
        for (var i = 0; i < 10; i++) at(second: i, north: i * 15.0),
      ]);

      expect(segments, hasLength(1));
      expect(segments.single, hasLength(10));
    });

    test('an interruption breaks the line in two', () {
      final segments = splitRouteAtGaps([
        for (var i = 0; i < 5; i++) at(second: i, north: i * 15.0),
        // The app was gone for twenty minutes and 12 km.
        for (var i = 0; i < 4; i++)
          at(second: 1200 + i, north: 12000 + i * 15.0),
      ]);

      expect(segments, hasLength(2));
      expect(segments.first, hasLength(5));
      expect(segments.last, hasLength(4));
    });

    test('every point survives the split exactly once', () {
      final points = [
        for (var i = 0; i < 6; i++) at(second: i, north: i * 15.0),
        for (var i = 0; i < 6; i++)
          at(second: 900 + i, north: 9000 + i * 15.0),
        for (var i = 0; i < 6; i++)
          at(second: 3000 + i, north: 30000 + i * 15.0),
      ];

      final segments = splitRouteAtGaps(points);
      final flattened = segments.expand((s) => s).toList();

      expect(segments, hasLength(3));
      expect(flattened, hasLength(points.length));
      for (var i = 0; i < points.length; i++) {
        expect(flattened[i], points[i].latLng);
      }
    });

    test('a parked stretch does not split the route', () {
      final segments = splitRouteAtGaps([
        at(second: 0, north: 0),
        at(second: 60, north: 900),
        // Twenty minutes parked, then away again from the same spot.
        at(second: 1300, north: 905),
        at(second: 1360, north: 1800),
      ]);

      expect(segments, hasLength(1));
    });

    test('an empty route produces nothing', () {
      expect(splitRouteAtGaps(const []), isEmpty);
    });

    test('a single point is kept rather than dropped', () {
      final segments = splitRouteAtGaps([at(second: 0, north: 0)]);

      expect(segments, hasLength(1));
      expect(segments.single, hasLength(1));
    });

    test('no line is drawn across the gap', () {
      // The whole point: the last position before the interruption and the
      // first after it never end up in the same polyline.
      final before = at(second: 10, north: 150);
      final after = at(second: 2000, north: 20000);

      final segments = splitRouteAtGaps([
        at(second: 0, north: 0),
        before,
        after,
        at(second: 2010, north: 20150),
      ]);

      for (final segment in segments) {
        final hasBoth =
            segment.contains(before.latLng) && segment.contains(after.latLng);
        expect(hasBoth, isFalse);
      }
    });
  });
}
