import 'package:car_tracker/core/navigation/arrival_detector.dart';
import 'package:car_tracker/core/navigation/off_route_detector.dart';
import 'package:car_tracker/core/navigation/route_progress_matcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'support/route_fixtures.dart';

const _distance = Distance();

void main() {
  group('placing the vehicle on the route', () {
    late RouteProgressMatcher matcher;
    late List<LatLng> line;

    setUp(() {
      // A kilometre due east, in ten 100 m segments, split into two steps.
      line = straightLine(count: 11, spacing: 100);
      matcher = RouteProgressMatcher(route: routeFrom(line, stepCount: 2));
    });

    test('at the start, everything is still ahead', () {
      final progress = matcher.locate(line.first)!;

      expect(progress.travelled, closeTo(0, 1));
      expect(progress.remainingDistance, closeTo(1000, 5));
      expect(progress.deviation, closeTo(0, 1));
      expect(progress.fraction, closeTo(0, 0.01));
    });

    test('halfway along, half is behind', () {
      final progress = matcher.locate(line[5])!;

      expect(progress.travelled, closeTo(500, 5));
      expect(progress.remainingDistance, closeTo(500, 5));
      expect(progress.fraction, closeTo(0.5, 0.02));
    });

    test('between two points, the position interpolates', () {
      final between = _distance.offset(line[2], 50, 90);
      final progress = matcher.locate(between)!;

      expect(progress.travelled, closeTo(250, 5));
    });

    test('a vehicle beside the road snaps onto it', () {
      // 20 m north of the line: on the road, off the polyline.
      final beside = _distance.offset(line[3], 20, 0);
      final progress = matcher.locate(beside)!;

      expect(progress.deviation, closeTo(20, 2));
      expect(progress.travelled, closeTo(300, 5));
      expect(progress.snapped.latitude, closeTo(line[3].latitude, 0.0005));
    });

    test('a vehicle in a field reports the real distance off', () {
      final away = _distance.offset(line[4], 300, 0);
      final progress = matcher.locate(away)!;

      expect(progress.deviation, closeTo(300, 10));
    });

    test('remaining duration scales with remaining distance', () {
      final route = routeFrom(line, stepCount: 2, duration: 600);
      final scaled = RouteProgressMatcher(route: route);

      final quarter = scaled.locate(line[3])!;
      expect(quarter.remainingDuration, closeTo(420, 20));

      final end = scaled.locate(line.last)!;
      expect(end.remainingDuration, closeTo(0, 5));
    });

    test('the next maneuver is the turn at the end of this step', () {
      final early = matcher.locate(line[1])!;

      expect(early.stepIndex, 0);
      expect(early.nextManeuver!.instruction, 'Turn left');
      // Step 0 runs to the halfway point, 500 m in.
      expect(early.distanceToManeuver, closeTo(400, 10));
    });

    test('distance to the maneuver shrinks as it is approached', () {
      final far = matcher.locate(line[1])!.distanceToManeuver;
      final near = matcher.locate(line[4])!.distanceToManeuver;

      expect(near, lessThan(far));
      expect(near, closeTo(100, 10));
    });

    test('past the last turn there is nothing more to announce', () {
      final progress = matcher.locate(line.last)!;

      expect(progress.remainingDistance, closeTo(0, 5));
      expect(progress.fraction, closeTo(1.0, 0.01));
    });

    test('a route with no geometry produces nothing rather than crashing', () {
      final empty = RouteProgressMatcher(
        route: routeFrom([line.first], stepCount: 1),
      );

      expect(empty.locate(line.first), isNull);
    });

    test('the speed limit comes from the step, when the step has one', () {
      final limited = RouteProgressMatcher(
        route: routeFrom(line, stepCount: 2, speedLimit: 16.6),
      );
      final unlimited = RouteProgressMatcher(
        route: routeFrom(line, stepCount: 2),
      );

      expect(limited.locate(line[2])!.speedLimit, closeTo(16.6, 0.1));

      // Nothing reported means nothing shown. Never a guess.
      expect(unlimited.locate(line[2])!.speedLimit, isNull);
    });
  });

  group('deciding the vehicle has left the route', () {
    late OffRouteDetector detector;

    setUp(() => detector = OffRouteDetector());

    test('a vehicle on the road is never off route', () {
      for (var i = 0; i < 20; i++) {
        expect(detector.update(deviation: 8), isFalse);
      }

      expect(detector.isOffRoute, isFalse);
    });

    test('one wild fix is noise, not a wrong turn', () {
      expect(detector.update(deviation: 5), isFalse);
      expect(detector.update(deviation: 400), isFalse);
      expect(detector.update(deviation: 6), isFalse);

      // The whole point: a single outlier must not throw away a good route.
      expect(detector.isOffRoute, isFalse);
      expect(detector.consecutiveOffRoute, 0);
    });

    test('a brief excursion is not a reroute either', () {
      detector.update(deviation: 200);
      detector.update(deviation: 200);
      detector.update(deviation: 10);

      expect(detector.isOffRoute, isFalse);
    });

    test('sustained deviation is believed', () {
      var triggered = false;
      for (var i = 0; i < OffRouteDetector.defaultSustainedFixes; i++) {
        triggered = detector.update(deviation: 200);
      }

      expect(triggered, isTrue);
      expect(detector.isOffRoute, isTrue);
    });

    test('and it fires exactly once, not on every fix afterwards', () {
      var fires = 0;
      for (var i = 0; i < 30; i++) {
        if (detector.update(deviation: 250)) fires++;
      }

      // Rerouting on every fix would mean thirty routing requests for one
      // wrong turn.
      expect(fires, 1);
    });

    test('a vague fix is evidence of nothing', () {
      for (var i = 0; i < 10; i++) {
        detector.update(deviation: 300, accuracy: 500);
      }

      expect(detector.isOffRoute, isFalse);
    });

    test('a fix cannot prove a deviation smaller than its own error', () {
      for (var i = 0; i < 10; i++) {
        // 60 m off, but the fix admits to ±60 m.
        detector.update(deviation: 60, accuracy: 60);
      }

      expect(detector.isOffRoute, isFalse);
    });

    test('resetting after a reroute starts the count again', () {
      for (var i = 0; i < 6; i++) {
        detector.update(deviation: 300);
      }
      expect(detector.isOffRoute, isTrue);

      detector.reset();
      expect(detector.isOffRoute, isFalse);
      expect(detector.consecutiveOffRoute, 0);
    });
  });

  group('deciding the vehicle has arrived', () {
    late ArrivalDetector detector;

    setUp(() => detector = ArrivalDetector());

    test('driving past the destination is not arriving', () {
      for (var i = 0; i < 10; i++) {
        expect(
          detector.update(distanceToDestination: 20, speed: 14),
          isFalse,
          reason: '50 km/h through the radius is not an arrival',
        );
      }

      expect(detector.hasArrived, isFalse);
    });

    test('stopping far away is not arriving either', () {
      for (var i = 0; i < 10; i++) {
        detector.update(distanceToDestination: 800, speed: 0);
      }

      expect(detector.hasArrived, isFalse);
    });

    test('one fix at the door is not enough', () {
      expect(detector.update(distanceToDestination: 10, speed: 0), isFalse);
      expect(detector.hasArrived, isFalse);
    });

    test('stopping at the destination, sustained, is arriving', () {
      var announced = false;
      for (var i = 0; i < ArrivalDetector.defaultSustainedFixes; i++) {
        announced = detector.update(distanceToDestination: 12, speed: 0.3);
      }

      expect(announced, isTrue);
      expect(detector.hasArrived, isTrue);
    });

    test('arrival is announced once', () {
      var fires = 0;
      for (var i = 0; i < 20; i++) {
        if (detector.update(distanceToDestination: 5, speed: 0)) fires++;
      }

      expect(fires, 1);
    });

    test('leaving the radius resets the count', () {
      detector.update(distanceToDestination: 10, speed: 0);
      detector.update(distanceToDestination: 10, speed: 0);
      detector.update(distanceToDestination: 900, speed: 20);

      expect(detector.update(distanceToDestination: 10, speed: 0), isFalse);
      expect(detector.hasArrived, isFalse);
    });
  });
}
