import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/services/trip/trip_analyzer.dart';
import 'package:flutter_test/flutter_test.dart';

/// Duration semantics.
///
/// Three user-facing durations, and the contract they keep:
///
///   total   = STOP pressed - START pressed
///   stopped = total - moving
///
/// Every kind of not-moving lands in stopped: traffic, waiting, parking, and
/// any stretch the user paused tracking. None of it is derived from how many
/// GPS points happened to arrive.
final DateTime start = DateTime.utc(2026, 8, 14, 10, 0, 0);

const analyzer = TripAnalyzer();

LocationPoint at({
  required int second,
  required double metres,
  required double speed,
}) {
  return LocationPoint(
    // ~111.19 m per milli-degree of latitude, matching the app's haversine.
    latitude: metres / 111190.0,
    longitude: 0,
    altitude: 100,
    speed: speed,
    bearing: 0,
    accuracy: 6,
    verticalAccuracy: 5,
    timestamp: start.add(Duration(seconds: second)),
  );
}

Trip session({
  required Duration length,
  Duration? paused,
  DateTime? startedAt,
}) {
  final from = startedAt ?? start;
  return Trip(
    name: 'Drive',
    vehicleId: 1,
    startTime: from,
    endTime: from.add(length),
    createdAt: from,
    startLatitude: 0,
    startLongitude: 0,
    pausedDuration: paused == null ? null : paused.inMilliseconds / 1000.0,
  );
}

/// A 1 Hz feed that drives for [drivingSeconds] out of [totalSeconds],
/// starting at [fromSecond].
List<LocationPoint> feed({
  required int fromSecond,
  required int toSecond,
  int? drivingUntil,
  double speed = 13.0,
  int everySeconds = 1,
}) {
  final points = <LocationPoint>[];
  var metres = 0.0;
  for (var second = fromSecond; second <= toSecond; second += everySeconds) {
    final moving = drivingUntil == null || second < drivingUntil;
    if (moving) metres += speed * everySeconds;
    points.add(at(second: second, metres: metres, speed: moving ? speed : 0));
  }
  return points;
}

void main() {
  group('A. continuous 60 minute trip', () {
    test('the total is the full hour', () {
      final result = analyzer.analyze(
        trip: session(length: const Duration(minutes: 60)),
        route: feed(fromSecond: 0, toSecond: 3600),
      );

      expect(result.totalDuration, const Duration(minutes: 60));
      expect(
        result.movingDuration + result.stoppedDuration,
        const Duration(minutes: 60),
      );
    });

    test('the last minutes parked do not shrink the total', () {
      // The 5 m movement filter stops accepting points once the car is
      // stationary, so the stored route ends four minutes before STOP.
      final result = analyzer.analyze(
        trip: session(length: const Duration(minutes: 60)),
        route: feed(fromSecond: 4, toSecond: 3360),
      );

      expect(result.totalDuration, const Duration(minutes: 60));
      // The unaccounted time is reported as stopped rather than lost.
      expect(
        result.stoppedDuration,
        greaterThan(const Duration(minutes: 3)),
      );
    });
  });

  group('B. continuous trip with sparse GPS', () {
    test('a point every five minutes still reports the full session', () {
      final result = analyzer.analyze(
        trip: session(length: const Duration(minutes: 60)),
        route: feed(fromSecond: 0, toSecond: 3300, everySeconds: 300),
      );

      expect(result.totalDuration, const Duration(minutes: 60));
      expect(
        result.movingDuration + result.stoppedDuration,
        const Duration(minutes: 60),
      );
      expect(result.pointCount, 12);
    });
  });

  group('C. intentional pause', () {
    test('a pause is stopped time, not a fourth duration', () {
      // 60 minute session, GPS shows 50 minutes of movement, 10 of which the
      // user spent paused. The pause is inside stopped and is not subtracted
      // from the total a second time.
      final result = analyzer.analyze(
        trip: session(
          length: const Duration(minutes: 60),
          paused: const Duration(minutes: 10),
        ),
        route: feed(fromSecond: 0, toSecond: 3000),
      );

      expect(result.totalDuration, const Duration(minutes: 60));
      expect(result.movingDuration, const Duration(minutes: 50));
      expect(result.stoppedDuration, const Duration(minutes: 10));
      expect(
        result.movingDuration + result.stoppedDuration,
        result.totalDuration,
      );
    });

    test('recording the pause changes nothing about the totals', () {
      // The same drive with and without the pause recorded reads the same,
      // because pause time was never being subtracted from anything.
      final route = feed(fromSecond: 0, toSecond: 3000);

      final withPause = analyzer.analyze(
        trip: session(
          length: const Duration(minutes: 60),
          paused: const Duration(minutes: 10),
        ),
        route: route,
      );
      final withoutPause = analyzer.analyze(
        trip: session(length: const Duration(minutes: 60)),
        route: route,
      );

      expect(withPause.totalDuration, withoutPause.totalDuration);
      expect(withPause.stoppedDuration, withoutPause.stoppedDuration);
    });

    test('a pause longer than the trip cannot make anything negative', () {
      final result = analyzer.analyze(
        trip: session(
          length: const Duration(minutes: 10),
          paused: const Duration(minutes: 30),
        ),
        route: feed(fromSecond: 0, toSecond: 600),
      );

      expect(result.totalDuration, const Duration(minutes: 10));
      expect(result.stoppedDuration.isNegative, isFalse);
      expect(
        result.movingDuration + result.stoppedDuration,
        result.totalDuration,
      );
    });
  });

  group('D. moving plus stopped', () {
    test('they always add up to the total', () {
      final result = analyzer.analyze(
        trip: session(
          length: const Duration(minutes: 60),
          paused: const Duration(minutes: 10),
        ),
        // Drives for 40 of the 50 recorded minutes.
        route: feed(fromSecond: 0, toSecond: 3000, drivingUntil: 2400),
      );

      expect(
        result.movingDuration + result.stoppedDuration,
        result.totalDuration,
      );
    });

    test('a trip with no movement at all is entirely stopped', () {
      final result = analyzer.analyze(
        trip: session(length: const Duration(minutes: 15)),
        route: feed(fromSecond: 0, toSecond: 900, drivingUntil: 0),
      );

      expect(result.movingDuration, Duration.zero);
      expect(result.stoppedDuration, const Duration(minutes: 15));
    });
  });

  group('E. GPS stream interruption without a pause', () {
    test('a ten minute outage stays inside the total', () {
      // Points for the first ten minutes and the last ten, nothing between.
      final route = [
        ...feed(fromSecond: 0, toSecond: 600),
        ...feed(fromSecond: 1200, toSecond: 1800),
      ];

      final result = analyzer.analyze(
        trip: session(length: const Duration(minutes: 30)),
        route: route,
      );

      expect(result.totalDuration, const Duration(minutes: 30));
      expect(
        result.movingDuration + result.stoppedDuration,
        const Duration(minutes: 30),
      );
    });

    test('losing GPS for the whole trip does not zero the total', () {
      final result = analyzer.analyze(
        trip: session(length: const Duration(minutes: 20)),
        route: [at(second: 5, metres: 0, speed: 0)],
      );

      expect(result.totalDuration, const Duration(minutes: 20));
      expect(result.movingDuration, Duration.zero);
      expect(result.stoppedDuration, const Duration(minutes: 20));
    });
  });

  group('F. point timestamps differ from the trip timestamps', () {
    test('total follows the session, not the point span', () {
      // GPS covers only the middle four minutes of a ten minute session.
      final result = analyzer.analyze(
        trip: session(length: const Duration(minutes: 10)),
        route: feed(fromSecond: 180, toSecond: 420),
      );

      expect(result.totalDuration, const Duration(minutes: 10));
      expect(
        result.samples.last.timestamp.difference(
          result.samples.first.timestamp,
        ),
        const Duration(minutes: 4),
      );
    });

    test('average speed is distance over the total, not the span', () {
      final result = analyzer.analyze(
        trip: session(length: const Duration(minutes: 10)),
        route: feed(fromSecond: 180, toSecond: 420),
      );

      final expected =
          result.totalDistance / result.totalDuration.inSeconds;
      expect(result.speed.average, closeTo(expected, 0.0001));
    });

    test('falls back to the point span when the trip has no end time', () {
      final result = analyzer.analyze(
        trip: Trip(
          name: 'Unfinished',
          vehicleId: 1,
          startTime: start,
          createdAt: start,
          startLatitude: 0,
          startLongitude: 0,
        ),
        route: feed(fromSecond: 0, toSecond: 120),
      );

      expect(result.totalDuration, const Duration(minutes: 2));
    });

    test('an end before the start is not trusted', () {
      final result = analyzer.analyze(
        trip: Trip(
          name: 'Clock jumped',
          vehicleId: 1,
          startTime: start,
          endTime: start.subtract(const Duration(minutes: 5)),
          createdAt: start,
          startLatitude: 0,
          startLongitude: 0,
        ),
        route: feed(fromSecond: 0, toSecond: 120),
      );

      expect(result.totalDuration, const Duration(minutes: 2));
      expect(result.totalDuration.isNegative, isFalse);
    });
  });

  group('G. degenerate trips', () {
    test('a two second trip reports two seconds, not zero', () {
      final result = analyzer.analyze(
        trip: session(length: const Duration(seconds: 2)),
        route: feed(fromSecond: 0, toSecond: 2),
      );

      expect(result.totalDuration, const Duration(seconds: 2));
      expect(
        result.movingDuration + result.stoppedDuration,
        const Duration(seconds: 2),
      );
    });

    test('a zero length session yields zeros, not NaN', () {
      final result = analyzer.analyze(
        trip: session(length: Duration.zero),
        route: [at(second: 0, metres: 0, speed: 0)],
      );

      expect(result.totalDuration, Duration.zero);
      expect(result.stoppedDuration, Duration.zero);
      expect(result.speed.average, 0);
      expect(result.speed.average.isNaN, isFalse);
    });

    test('an empty route with a real session still reports the session', () {
      final result = analyzer.analyze(
        trip: session(length: const Duration(minutes: 5)),
        route: const [],
      );

      expect(result.totalDuration, const Duration(minutes: 5));
      expect(result.stoppedDuration, const Duration(minutes: 5));
      expect(result.speed.average, 0);
    });

    test('a nonsense paused value cannot corrupt the durations', () {
      for (final paused in [double.nan, double.infinity, -60.0]) {
        final result = analyzer.analyze(
          trip: Trip(
            name: 'Odd',
            vehicleId: 1,
            startTime: start,
            endTime: start.add(const Duration(minutes: 10)),
            createdAt: start,
            startLatitude: 0,
            startLongitude: 0,
            pausedDuration: paused,
          ),
          route: feed(fromSecond: 0, toSecond: 600),
        );

        expect(
          result.totalDuration,
          const Duration(minutes: 10),
          reason: 'pausedDuration $paused should not corrupt the total',
        );
        expect(
          result.movingDuration + result.stoppedDuration,
          result.totalDuration,
        );
      }
    });
  });
}
