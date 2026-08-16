import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/services/trip/trip_analyzer.dart';
import 'package:flutter_test/flutter_test.dart';

/// 0.001 degrees of latitude is ~111.19 m at the equator, which is what the
/// haversine in TripAnalyzer will produce for these fixtures.
const double metresPerMilliDegree = 111.19;

final DateTime baseTime = DateTime.utc(2026, 1, 1, 8, 0, 0);

LocationPoint point({
  required int secondsOffset,
  double latMilliDegrees = 0,
  double speed = 0,
  double altitude = 0,
  double accuracy = 5,
  double? verticalAccuracy,
}) {
  return LocationPoint(
    latitude: latMilliDegrees * 0.001,
    longitude: 0,
    altitude: altitude,
    speed: speed,
    bearing: 0,
    accuracy: accuracy,
    verticalAccuracy: verticalAccuracy,
    timestamp: baseTime.add(Duration(seconds: secondsOffset)),
  );
}

Trip trip({DateTime? start, DateTime? end, int vehicleId = 1}) {
  return Trip(
    name: 'Test Trip',
    vehicleId: vehicleId,
    startTime: start ?? baseTime,
    endTime: end,
    createdAt: baseTime,
    startLatitude: 0,
    startLongitude: 0,
  );
}

void main() {
  const analyzer = TripAnalyzer();

  group('edge cases', () {
    test('empty route produces a zeroed analysis without throwing', () {
      final result = analyzer.analyze(trip: trip(), route: const []);

      expect(result.pointCount, 0);
      expect(result.hasRoute, isFalse);
      expect(result.totalDistance, 0);
      expect(result.totalDuration, Duration.zero);
      expect(result.movingDuration, Duration.zero);
      expect(result.stoppedDuration, Duration.zero);
      expect(result.speed.average, 0);
      expect(result.speed.max, 0);
      expect(result.stops.count, 0);
      expect(result.gps.storedPoints, 0);
      expect(result.gradient.isReliable, isFalse);
      expect(result.elevation.isReliable, isFalse);
    });

    test('single point yields no distance, duration, or stops', () {
      final result = analyzer.analyze(
        trip: trip(),
        route: [point(secondsOffset: 0, altitude: 100, speed: 5)],
      );

      expect(result.pointCount, 1);
      expect(result.hasRoute, isFalse);
      expect(result.totalDistance, 0);
      expect(result.totalDuration, Duration.zero);
      expect(result.movingDuration, Duration.zero);
      expect(result.speed.max, 5);
      expect(result.elevation.start, 100);
      expect(result.elevation.end, 100);
      expect(result.elevation.ascent, 0);
      expect(result.gradient.isReliable, isFalse);
    });

    test('non-finite coordinates are dropped before analysis', () {
      final route = [
        point(secondsOffset: 0, latMilliDegrees: 0),
        LocationPoint(
          latitude: double.nan,
          longitude: 0,
          altitude: 0,
          speed: 0,
          bearing: 0,
          accuracy: 5,
          timestamp: baseTime.add(const Duration(seconds: 5)),
        ),
        LocationPoint(
          latitude: 0.001,
          longitude: double.infinity,
          altitude: 0,
          speed: 0,
          bearing: 0,
          accuracy: 5,
          timestamp: baseTime.add(const Duration(seconds: 6)),
        ),
        point(secondsOffset: 10, latMilliDegrees: 1),
      ];

      final result = analyzer.analyze(trip: trip(), route: route);

      expect(result.pointCount, 2);
      expect(result.totalDistance, closeTo(metresPerMilliDegree, 1));
      expect(result.totalDistance.isFinite, isTrue);
    });

    test('non-finite speed and altitude are coerced, never propagated', () {
      final route = [
        LocationPoint(
          latitude: 0,
          longitude: 0,
          altitude: double.nan,
          speed: double.infinity,
          bearing: 0,
          accuracy: double.nan,
          timestamp: baseTime,
        ),
        point(secondsOffset: 10, latMilliDegrees: 1, speed: 10, altitude: 5),
      ];

      final result = analyzer.analyze(trip: trip(), route: route);

      expect(result.speed.max.isFinite, isTrue);
      expect(result.speed.average.isFinite, isTrue);
      expect(result.elevation.min.isFinite, isTrue);
      expect(result.elevation.max.isFinite, isTrue);
      expect(result.gps.averageAccuracy.isFinite, isTrue);
    });

    test('unsorted input is ordered by timestamp', () {
      final route = [
        point(secondsOffset: 20, latMilliDegrees: 2),
        point(secondsOffset: 0, latMilliDegrees: 0),
        point(secondsOffset: 10, latMilliDegrees: 1),
      ];

      final result = analyzer.analyze(trip: trip(), route: route);

      expect(result.totalDuration, const Duration(seconds: 20));
      expect(result.totalDistance, closeTo(metresPerMilliDegree * 2, 1));
    });
  });

  group('distance and duration', () {
    test('distance accumulates across the route', () {
      final route = [
        point(secondsOffset: 0, latMilliDegrees: 0),
        point(secondsOffset: 10, latMilliDegrees: 1),
        point(secondsOffset: 20, latMilliDegrees: 2),
        point(secondsOffset: 30, latMilliDegrees: 3),
      ];

      final result = analyzer.analyze(trip: trip(), route: route);

      expect(result.totalDistance, closeTo(metresPerMilliDegree * 3, 1));
    });

    test('total covers the session, not just the span of the points', () {
      final start = baseTime.subtract(const Duration(minutes: 5));
      final end = baseTime.add(const Duration(minutes: 5));

      final result = analyzer.analyze(
        trip: trip(start: start, end: end),
        route: [
          point(secondsOffset: 0),
          point(secondsOffset: 60, latMilliDegrees: 1),
        ],
      );

      // The GPS only covered a minute of a ten minute session; the other nine
      // are still part of the trip, not time that vanishes.
      expect(result.totalDuration, const Duration(minutes: 10));
      expect(
        result.movingDuration + result.stoppedDuration,
        const Duration(minutes: 10),
      );
    });

    test('total falls back to the point span with no end time', () {
      final result = analyzer.analyze(
        trip: trip(end: null),
        route: [
          point(secondsOffset: 0),
          point(secondsOffset: 45, latMilliDegrees: 1),
        ],
      );

      expect(result.totalDuration, const Duration(seconds: 45));
    });

    test('moving and stopped durations split on the speed threshold', () {
      // A segment counts as moving when the mean of its two endpoint speeds
      // clears the threshold, matching TripStatisticsService. So the
      // decelerating segment (10 -> 0) still counts as moving, and only the
      // 0 -> 0 span between t=20 and t=50 is stopped.
      final route = [
        point(secondsOffset: 0, latMilliDegrees: 0, speed: 10),
        point(secondsOffset: 10, latMilliDegrees: 1, speed: 10),
        point(secondsOffset: 20, latMilliDegrees: 1, speed: 0),
        point(secondsOffset: 50, latMilliDegrees: 1, speed: 0),
        point(secondsOffset: 60, latMilliDegrees: 2, speed: 10),
      ];

      final result = analyzer.analyze(trip: trip(), route: route);

      expect(result.totalDuration, const Duration(seconds: 60));
      expect(result.movingDuration, const Duration(seconds: 30));
      expect(result.stoppedDuration, const Duration(seconds: 30));
      expect(
        result.movingDuration + result.stoppedDuration,
        result.totalDuration,
      );
    });
  });

  group('speed', () {
    test('average uses total time, moving average uses moving time', () {
      // Moving: 0->10s and the 10->20s deceleration = 20s.
      // Stopped: the 20->60s span at rest = 40s. Total = 60s.
      final route = [
        point(secondsOffset: 0, latMilliDegrees: 0, speed: 10),
        point(secondsOffset: 10, latMilliDegrees: 1, speed: 10),
        point(secondsOffset: 20, latMilliDegrees: 1, speed: 0),
        point(secondsOffset: 60, latMilliDegrees: 1, speed: 0),
      ];

      final result = analyzer.analyze(trip: trip(), route: route);
      final distance = result.totalDistance;

      expect(result.movingDuration, const Duration(seconds: 20));
      expect(result.speed.average, closeTo(distance / 60, 0.01));
      expect(result.speed.movingAverage, closeTo(distance / 20, 0.01));
      expect(result.speed.movingAverage, greaterThan(result.speed.average));
    });

    test('max, median and 85th percentile', () {
      final route = [
        for (var i = 0; i < 5; i++)
          point(
            secondsOffset: i * 10,
            latMilliDegrees: i.toDouble(),
            speed: [0.0, 10.0, 20.0, 30.0, 40.0][i],
          ),
      ];

      final result = analyzer.analyze(trip: trip(), route: route);

      expect(result.speed.max, 40);
      expect(result.speed.median, 20);
      expect(result.speed.percentile85, closeTo(34, 0.01));
    });

    test('zero-length recording does not divide by zero', () {
      final route = [
        point(secondsOffset: 0, speed: 5),
        point(secondsOffset: 0, speed: 5),
      ];

      final result = analyzer.analyze(trip: trip(), route: route);

      expect(result.speed.average, 0);
      expect(result.speed.movingAverage, 0);
      expect(result.speed.average.isFinite, isTrue);
    });
  });

  group('elevation', () {
    test('min, max, start, end and net change', () {
      final route = [
        for (var i = 0; i < 6; i++)
          point(
            secondsOffset: i * 10,
            latMilliDegrees: i.toDouble(),
            altitude: [100.0, 120.0, 140.0, 130.0, 110.0, 150.0][i],
          ),
      ];

      final result = analyzer.analyze(trip: trip(), route: route);

      expect(result.elevation.start, 100);
      expect(result.elevation.end, 150);
      expect(result.elevation.min, 100);
      expect(result.elevation.max, 150);
      expect(result.elevation.net, 50);
      expect(result.elevation.isReliable, isTrue);
    });

    test('sustained climb registers ascent and no descent', () {
      final route = [
        for (var i = 0; i < 12; i++)
          point(
            secondsOffset: i * 10,
            latMilliDegrees: i.toDouble(),
            altitude: 100.0 + i * 10,
          ),
      ];

      final result = analyzer.analyze(trip: trip(), route: route);

      expect(result.elevation.ascent, greaterThan(50));
      expect(result.elevation.descent, 0);
    });

    test('small altitude jitter does not accumulate as ascent', () {
      // A parked car whose reported altitude wobbles +/-1.5m.
      final route = [
        for (var i = 0; i < 40; i++)
          point(
            secondsOffset: i * 5,
            latMilliDegrees: 0,
            altitude: 100.0 + (i.isEven ? 1.5 : -1.5),
          ),
      ];

      final result = analyzer.analyze(trip: trip(), route: route);

      expect(result.elevation.ascent, 0);
      expect(result.elevation.descent, 0);
    });
  });

  group('gradient', () {
    test('steady climb yields a plausible positive grade', () {
      // ~111m of travel per step, rising 5m each: roughly a 4.5% grade.
      final route = [
        for (var i = 0; i < 10; i++)
          point(
            secondsOffset: i * 10,
            latMilliDegrees: i.toDouble(),
            altitude: 100.0 + i * 5,
          ),
      ];

      final result = analyzer.analyze(trip: trip(), route: route);

      expect(result.gradient.isReliable, isTrue);
      expect(result.gradient.maxUphill, greaterThan(0));
      expect(result.gradient.maxUphill, lessThan(10));
      expect(result.gradient.averageUphill, greaterThan(0));
    });

    test('a single noisy altitude spike is not reported as a cliff', () {
      final route = [
        for (var i = 0; i < 10; i++)
          point(
            secondsOffset: i * 10,
            latMilliDegrees: i.toDouble(),
            // One 60m spike in an otherwise flat route.
            altitude: i == 5 ? 160.0 : 100.0,
          ),
      ];

      final result = analyzer.analyze(trip: trip(), route: route);

      expect(result.gradient.maxUphill, lessThanOrEqualTo(30));
      expect(result.gradient.maxDownhill, greaterThanOrEqualTo(-30));
    });

    test('routes too short for a segment report as unreliable', () {
      // Two points a few metres apart cannot support a slope.
      final route = [
        point(secondsOffset: 0, latMilliDegrees: 0, altitude: 100),
        point(secondsOffset: 10, latMilliDegrees: 0.05, altitude: 110),
      ];

      final result = analyzer.analyze(trip: trip(), route: route);

      expect(result.gradient.isReliable, isFalse);
      expect(result.gradient.maxUphill, 0);
    });
  });

  group('stops', () {
    test('detects a stop longer than the minimum and measures it', () {
      final route = [
        point(secondsOffset: 0, latMilliDegrees: 0, speed: 10),
        point(secondsOffset: 10, latMilliDegrees: 1, speed: 0),
        point(secondsOffset: 70, latMilliDegrees: 1, speed: 0),
        point(secondsOffset: 80, latMilliDegrees: 2, speed: 10),
      ];

      final result = analyzer.analyze(trip: trip(), route: route);

      expect(result.stops.count, 1);
      expect(result.stops.longest, const Duration(seconds: 70));
      expect(result.stops.totalStopped, const Duration(seconds: 70));
    });

    test('brief pauses below the minimum are ignored', () {
      final route = [
        point(secondsOffset: 0, latMilliDegrees: 0, speed: 10),
        point(secondsOffset: 10, latMilliDegrees: 1, speed: 0),
        point(secondsOffset: 15, latMilliDegrees: 1, speed: 10),
        point(secondsOffset: 25, latMilliDegrees: 2, speed: 10),
      ];

      final result = analyzer.analyze(trip: trip(), route: route);

      expect(result.stops.count, 0);
      expect(result.stops.totalStopped, Duration.zero);
    });
  });

  group('gps quality', () {
    test('accuracy aggregates over stored points', () {
      final route = [
        point(secondsOffset: 0, accuracy: 4, verticalAccuracy: 6),
        point(secondsOffset: 10, latMilliDegrees: 1, accuracy: 10),
        point(
          secondsOffset: 20,
          latMilliDegrees: 2,
          accuracy: 16,
          verticalAccuracy: 12,
        ),
      ];

      final result = analyzer.analyze(trip: trip(), route: route);

      expect(result.gps.storedPoints, 3);
      expect(result.gps.averageAccuracy, closeTo(10, 0.01));
      expect(result.gps.bestAccuracy, 4);
      expect(result.gps.worstAccuracy, 16);
      expect(result.gps.averageVerticalAccuracy, closeTo(9, 0.01));
      expect(result.gps.pointsWithVerticalAccuracy, 2);
    });

    test('vertical accuracy is null when no point reported it', () {
      final route = [
        point(secondsOffset: 0),
        point(secondsOffset: 10, latMilliDegrees: 1),
      ];

      final result = analyzer.analyze(trip: trip(), route: route);

      expect(result.gps.averageVerticalAccuracy, isNull);
      expect(result.gps.pointsWithVerticalAccuracy, 0);
    });

    test('stored point count matches the analysed sample count', () {
      final route = [
        for (var i = 0; i < 7; i++)
          point(secondsOffset: i * 10, latMilliDegrees: i.toDouble()),
      ];

      final result = analyzer.analyze(trip: trip(), route: route);

      expect(result.gps.storedPoints, result.pointCount);
      expect(result.pointCount, 7);
    });
  });

  group('vehicle and fuel', () {
    final route = [
      point(secondsOffset: 0, latMilliDegrees: 0, speed: 10),
      point(secondsOffset: 100, latMilliDegrees: 90, speed: 10),
    ];

    test('vehicle analysis is absent when no vehicle is supplied', () {
      final result = analyzer.analyze(trip: trip(), route: route);
      expect(result.vehicle, isNull);
    });

    test('fuel figures are null when the vehicle has no economy set', () {
      final result = analyzer.analyze(
        trip: trip(),
        route: route,
        vehicle: const Vehicle(id: 1, name: 'Car'),
        vehicleTrips: [trip()],
      );

      final vehicle = result.vehicle;
      expect(vehicle, isNotNull);
      expect(vehicle!.hasFuelEconomy, isFalse);
      expect(vehicle.tripFuelLitres, isNull);
      expect(vehicle.lifetimeFuelLitres, isNull);
      expect(vehicle.tripFuelCost, isNull);
    });

    test('litres are estimated from configured economy', () {
      final result = analyzer.analyze(
        trip: trip(),
        route: route,
        vehicle: const Vehicle(id: 1, name: 'Car', fuelEconomy: 10),
        vehicleTrips: const [],
      );

      final vehicle = result.vehicle!;
      final expectedLitres = (result.totalDistance / 1000.0) * 0.1;

      expect(vehicle.hasFuelEconomy, isTrue);
      expect(vehicle.tripFuelLitres, closeTo(expectedLitres, 0.0001));
      // Cost still unavailable without a configured price.
      expect(vehicle.tripFuelCost, isNull);
      expect(vehicle.hasFuelCost, isFalse);
    });

    test('cost is estimated only when both economy and price are set', () {
      final result = analyzer.analyze(
        trip: trip(),
        route: route,
        vehicle: const Vehicle(
          id: 1,
          name: 'Car',
          fuelEconomy: 10,
          fuelPricePerLitre: 3,
        ),
        vehicleTrips: const [],
      );

      final vehicle = result.vehicle!;
      expect(vehicle.hasFuelCost, isTrue);
      expect(vehicle.tripFuelCost, closeTo(vehicle.tripFuelLitres! * 3, 0.0001));
    });

    test('non-positive economy is rejected rather than dividing oddly', () {
      final result = analyzer.analyze(
        trip: trip(),
        route: route,
        vehicle: const Vehicle(id: 1, name: 'Car', fuelEconomy: 0),
      );

      expect(result.vehicle!.tripFuelLitres, isNull);
    });

    test('lifetime totals aggregate across the vehicle trips', () {
      final trips = [
        trip().copyWith(totalDistance: 10000, movingDuration: 600),
        trip().copyWith(totalDistance: 30000, movingDuration: 1200),
        trip().copyWith(totalDistance: 5000, movingDuration: 300),
      ];

      final result = analyzer.analyze(
        trip: trip(),
        route: route,
        vehicle: const Vehicle(id: 1, name: 'Car'),
        vehicleTrips: trips,
      );

      final vehicle = result.vehicle!;
      expect(vehicle.tripCount, 3);
      expect(vehicle.lifetimeDistance, 45000);
      expect(vehicle.longestTripDistance, 30000);
      expect(vehicle.lifetimeDrivingTime, const Duration(seconds: 2100));
      expect(vehicle.averageTripDistance, closeTo(15000, 0.01));
      expect(vehicle.lifetimeAverageSpeed, closeTo(45000 / 2100, 0.01));
    });

    test('lifetime stats stay finite with no trips', () {
      final result = analyzer.analyze(
        trip: trip(),
        route: route,
        vehicle: const Vehicle(id: 1, name: 'Car'),
        vehicleTrips: const [],
      );

      final vehicle = result.vehicle!;
      expect(vehicle.tripCount, 0);
      expect(vehicle.averageTripDistance, 0);
      expect(vehicle.lifetimeAverageSpeed, 0);
      expect(vehicle.lifetimeAverageSpeed.isFinite, isTrue);
    });

    test('trips with null distances do not corrupt totals', () {
      final result = analyzer.analyze(
        trip: trip(),
        route: route,
        vehicle: const Vehicle(id: 1, name: 'Car'),
        vehicleTrips: [trip(), trip().copyWith(totalDistance: 1000)],
      );

      expect(result.vehicle!.lifetimeDistance, 1000);
      expect(result.vehicle!.lifetimeDistance.isFinite, isTrue);
    });
  });
}
