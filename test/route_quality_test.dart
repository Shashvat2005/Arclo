import 'package:car_tracker/core/location/accuracy_mode.dart';
import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime t0 = DateTime.utc(2026, 8, 17, 10, 0, 0);

const double metresPerDegree = 111190.0;

/// A fix [north] metres north and [east] metres east of the origin.
LocationPoint fix({
  double second = 0,
  double north = 0,
  double east = 0,
  double accuracy = 5,
  double speed = 15,
  double bearing = 0,
}) {
  return LocationPoint(
    latitude: north / metresPerDegree,
    longitude: east / metresPerDegree,
    altitude: 10,
    speed: speed,
    bearing: bearing,
    accuracy: accuracy,
    verticalAccuracy: 4,
    timestamp: t0.add(Duration(milliseconds: (second * 1000).round())),
  );
}

/// Feeds a run of fixes and reports which became route points.
List<FilterResultType> run(
  LocationFilter filter,
  List<LocationPoint> points,
) {
  return points.map((p) => filter.process(p).type).toList();
}

void main() {
  group('normal driving is untouched', () {
    test('a straight run at speed keeps every fix', () {
      final filter = LocationFilter();

      // 15 m/s, one fix a second, clean 5 m accuracy.
      final results = run(filter, [
        for (var i = 0; i < 10; i++)
          fix(second: i.toDouble(), north: i * 15.0),
      ]);

      expect(results.every((r) => r == FilterResultType.accepted), isTrue,
          reason: '$results');
    });

    test('a sharp turn is not smoothed away', () {
      final filter = LocationFilter();

      // North for three fixes, then a hard right and east for three. Every
      // leg is a legitimate 15 m/s.
      final results = run(filter, [
        fix(second: 0, north: 0),
        fix(second: 1, north: 15, bearing: 0),
        fix(second: 2, north: 30, bearing: 0),
        fix(second: 3, north: 30, east: 15, bearing: 90),
        fix(second: 4, north: 30, east: 30, bearing: 90),
        fix(second: 5, north: 30, east: 45, bearing: 90),
      ]);

      expect(results.every((r) => r == FilterResultType.accepted), isTrue,
          reason: '$results');
    });

    test('highway speed is not mistaken for a jump', () {
      final filter = LocationFilter();

      // 33 m/s, about 120 km/h.
      final results = run(filter, [
        for (var i = 0; i < 6; i++)
          fix(second: i.toDouble(), north: i * 33.0, speed: 33),
      ]);

      expect(results.every((r) => r == FilterResultType.accepted), isTrue,
          reason: '$results');
    });

    test('slow movement with good accuracy still records', () {
      final filter = LocationFilter();

      // Crawling at 3 m/s. Fixes every two seconds clear the 5 m threshold.
      final results = run(filter, [
        for (var i = 0; i < 5; i++)
          fix(second: i * 2.0, north: i * 6.0, speed: 3),
      ]);

      expect(results.every((r) => r == FilterResultType.accepted), isTrue,
          reason: '$results');
    });
  });

  group('poor accuracy degrades the route without breaking it', () {
    test('a 20 m fix that really moved 30 m is kept', () {
      final filter = LocationFilter();
      filter.process(fix(second: 0, accuracy: 20));

      final result = filter.process(
        fix(second: 2, north: 30, accuracy: 20, speed: 15),
      );

      // Worse-than-usual accuracy is not itself a reason to drop a point.
      expect(result.type, FilterResultType.accepted);
    });

    test('a 50 m fix that "moved" 10 m is not believed', () {
      final filter = LocationFilter(
        settings: LocationAccuracyMode.maximum.filterSettings,
      );
      filter.process(fix(second: 0, accuracy: 50));

      final result = filter.process(
        fix(second: 1, north: 10, accuracy: 50, speed: 8),
      );

      // The movement is inside the noise: 10 m between two fixes that could
      // each be 50 m out says nothing at all.
      expect(result.type, FilterResultType.uncertainMovement);
      // Still an observation: stop detection and quality reporting need it.
      expect(result.isUsableObservation, isTrue);
    });

    test('the same fix is kept once it has really travelled', () {
      final filter = LocationFilter(
        settings: LocationAccuracyMode.maximum.filterSettings,
      );
      filter.process(fix(second: 0, accuracy: 50));

      // Rejection holds the previous point as the anchor, so a vehicle that
      // is genuinely moving rejoins the route a few fixes later.
      expect(
        filter.process(fix(second: 1, north: 10, accuracy: 50)).accepted,
        isFalse,
      );
      expect(
        filter.process(fix(second: 4, north: 60, accuracy: 50)).accepted,
        isTrue,
      );
    });
  });

  group('impossible geometry is rejected', () {
    test('an isolated 100 m jump does not become a route point', () {
      final filter = LocationFilter();

      run(filter, [
        fix(second: 0, north: 0),
        fix(second: 1, north: 15),
        fix(second: 2, north: 30),
      ]);

      // One second later, 100 m sideways, while still reporting 15 m/s.
      final spike = filter.process(
        fix(second: 3, north: 30, east: 100, accuracy: 18, speed: 15),
      );

      expect(spike.type, FilterResultType.implausibleJump);
      expect(filter.lastAcceptedPoint!.longitude, 0);
    });

    test('the out-and-back artifact never appears', () {
      final filter = LocationFilter();

      run(filter, [fix(second: 0), fix(second: 1, north: 15)]);

      // Jump away and immediately back: the shape that draws a spike.
      final away = filter.process(
        fix(second: 2, north: 15, east: 90, accuracy: 18, speed: 15),
      );
      final back = filter.process(fix(second: 3, north: 30, speed: 15));

      expect(away.type, FilterResultType.implausibleJump);
      // The route carries on from where it really was.
      expect(back.accepted, isTrue);
      expect(filter.lastAcceptedPoint!.longitude, 0);
    });

    test('a jump under the absolute speed cap is still caught', () {
      final filter = LocationFilter();
      filter.process(fix(second: 0));

      // 60 m in one second is 216 km/h: under the 252 km/h cap, but the fix
      // itself says it is doing 15 m/s, so it did not travel there.
      final result = filter.process(
        fix(second: 1, north: 60, accuracy: 18, speed: 15),
      );

      expect(result.type, FilterResultType.implausibleJump);
    });

    test('a fix with no speed reading is judged on the cap alone', () {
      final filter = LocationFilter();
      filter.process(fix(second: 0));

      // Core Location reports a negative speed when it has none, so the
      // cross-check cannot run; the absolute cap still does.
      final result = filter.process(
        fix(second: 1, north: 200, accuracy: 18, speed: -1),
      );

      expect(result.type, FilterResultType.implausibleJump);
    });

    test('stationary noise does not draw spikes', () {
      final filter = LocationFilter();
      filter.process(fix(second: 0, accuracy: 25, speed: 0));

      // Parked with a wandering fix: metres of drift, no real movement.
      final results = run(filter, [
        fix(second: 1, north: 8, east: -6, accuracy: 25, speed: 0),
        fix(second: 2, north: -5, east: 9, accuracy: 25, speed: 0),
        fix(second: 3, north: 11, east: 4, accuracy: 25, speed: 0),
      ]);

      expect(results.any((r) => r == FilterResultType.accepted), isFalse,
          reason: '$results');
    });

    test('real movement right after a noisy period is picked up', () {
      final filter = LocationFilter();
      filter.process(fix(second: 0, accuracy: 25, speed: 0));
      filter.process(fix(second: 1, north: 8, accuracy: 25, speed: 0));

      // Pulling away for real.
      final moving = filter.process(
        fix(second: 4, north: 60, accuracy: 12, speed: 18),
      );

      expect(moving.accepted, isTrue);
    });

    test('a GPS outage fabricates nothing', () {
      final filter = LocationFilter();
      filter.process(fix(second: 0));

      // Nothing arrives for thirty seconds, then a fix a plausible distance
      // away. Long gaps are not themselves suspicious.
      final afterGap = filter.process(
        fix(second: 30, north: 400, accuracy: 10, speed: 15),
      );

      expect(afterGap.accepted, isTrue);
      // An invalid fix during the outage is not a route point and not a
      // baseline either.
      final invalid = filter.process(fix(second: 31, north: 9000, accuracy: -1));
      expect(invalid.accepted, isFalse);
      expect(invalid.isUsableObservation, isFalse);
      expect(filter.lastAcceptedPoint!.timestamp, afterGap.observation.timestamp);
    });
  });

  group('accuracy modes', () {
    test('Maximum keeps more detail without allowing worse geometry', () {
      final maximum = LocationFilter(
        settings: LocationAccuracyMode.maximum.filterSettings,
      );
      final navigation = LocationFilter(
        settings: LocationAccuracyMode.navigation.filterSettings,
      );

      // The same clean 3 m steps, with accuracy fine enough that 3 m is
      // resolvable: Maximum records them, Navigation's 5 m stride does not.
      // (With a 4 m fix the uncertainty gate would bind first for both, which
      // is the point of it — 2 m of movement is not visible through 4 m of
      // doubt.)
      final detail = [
        for (var i = 0; i < 4; i++)
          fix(second: i * 0.5, north: i * 3.0, accuracy: 2, speed: 6),
      ];
      expect(
        run(maximum, detail).where((r) => r == FilterResultType.accepted).length,
        greaterThan(
          run(navigation, List.of(detail))
              .where((r) => r == FilterResultType.accepted)
              .length,
        ),
      );

      // And the same impossible jump is refused by both.
      for (final filter in [
        LocationFilter(settings: LocationAccuracyMode.maximum.filterSettings),
        LocationFilter(settings: LocationAccuracyMode.navigation.filterSettings),
      ]) {
        filter.process(fix(second: 0, accuracy: 8));
        final jump = filter.process(
          fix(second: 1, north: 120, accuracy: 45, speed: 12),
        );
        expect(jump.accepted, isFalse, reason: '${filter.settings.maxAccuracy}');
      }
    });

    test('every mode gates movement against the fix\'s own uncertainty', () {
      for (final mode in LocationAccuracyMode.values) {
        expect(
          mode.filterSettings.accuracyMovementFactor,
          greaterThan(0),
          reason: mode.name,
        );
      }
    });
  });

  group('observations survive route rejection', () {
    test('every rejection reason still yields a usable observation', () {
      final filter = LocationFilter();
      filter.process(fix(second: 0, accuracy: 8));

      final rejections = [
        // too close
        filter.process(fix(second: 1, north: 1, accuracy: 8)),
        // uncertain movement
        filter.process(fix(second: 2, north: 12, accuracy: 18, speed: 0)),
        // implausible jump
        filter.process(fix(second: 3, north: 150, accuracy: 15, speed: 10)),
      ];

      for (final result in rejections) {
        expect(result.accepted, isFalse, reason: '${result.type}');
        expect(
          result.isUsableObservation,
          isTrue,
          reason: '${result.type} must still feed stops and quality',
        );
      }
    });
  });
}
