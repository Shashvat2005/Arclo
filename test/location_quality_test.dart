import 'package:car_tracker/core/location/accuracy_mode.dart';
import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/core/location/location_quality.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime t0 = DateTime.utc(2026, 8, 14, 10, 0, 0);

const double metresPerDegree = 111190.0;

LocationPoint fix({
  int second = 0,
  double metresNorth = 0,
  double accuracy = 6,
  double speed = 10,
  double bearing = 90,
}) {
  return LocationPoint(
    latitude: metresNorth / metresPerDegree,
    longitude: 0,
    altitude: 10,
    speed: speed,
    bearing: bearing,
    accuracy: accuracy,
    verticalAccuracy: 4,
    timestamp: t0.add(Duration(seconds: second)),
  );
}

void main() {
  group('grading a fix', () {
    test('accuracy maps onto the documented bands', () {
      expect(
        LocationQualityRating.qualityOf(3),
        LocationQuality.excellent,
      );
      expect(LocationQualityRating.qualityOf(10), LocationQuality.good);
      expect(LocationQualityRating.qualityOf(25), LocationQuality.fair);
      expect(LocationQualityRating.qualityOf(80), LocationQuality.poor);
      expect(LocationQualityRating.qualityOf(2000), LocationQuality.invalid);
    });

    test('a negative accuracy means Core Location had no fix', () {
      // Apple returns a negative horizontal accuracy for an invalid position;
      // treating it as "very precise" would be the worst possible reading.
      expect(LocationQualityRating.qualityOf(-1), LocationQuality.invalid);
      expect(
        LocationQualityRating.qualityOf(double.nan),
        LocationQuality.invalid,
      );
    });

    test('impossible coordinates are invalid whatever the accuracy says', () {
      final assessment = LocationQualityRating.assess(
        LocationPoint(
          latitude: 95,
          longitude: 0,
          altitude: 0,
          speed: 5,
          bearing: 0,
          accuracy: 1,
          timestamp: t0,
        ),
      );

      expect(assessment.quality, LocationQuality.invalid);
      expect(assessment.isUsable, isFalse);
    });

    test('speed and course are graded separately from position', () {
      final noSpeedOrCourse = LocationQualityRating.assess(
        fix(speed: -1, bearing: -1, accuracy: 4),
      );

      // A perfectly good position can still carry no speed or heading, which
      // is normal at a standstill.
      expect(noSpeedOrCourse.quality, LocationQuality.excellent);
      expect(noSpeedOrCourse.hasUsableSpeed, isFalse);
      expect(noSpeedOrCourse.hasUsableCourse, isFalse);

      final complete = LocationQualityRating.assess(fix());
      expect(complete.hasUsableSpeed, isTrue);
      expect(complete.hasUsableCourse, isTrue);
    });

    test('only the top three grades are dependable', () {
      expect(LocationQuality.excellent.isDependable, isTrue);
      expect(LocationQuality.good.isDependable, isTrue);
      expect(LocationQuality.fair.isDependable, isTrue);
      expect(LocationQuality.poor.isDependable, isFalse);
      expect(LocationQuality.invalid.isDependable, isFalse);
      expect(LocationQuality.poor.isUsable, isTrue);
      expect(LocationQuality.invalid.isUsable, isFalse);
    });
  });

  group('route filtering keeps the observation', () {
    test('a fix too close to the last one is still a usable observation', () {
      final filter = LocationFilter();
      filter.process(fix(second: 0));

      // Parked: 1 m of drift, well under the 5 m movement threshold.
      final result = filter.process(fix(second: 1, metresNorth: 1));

      expect(result.accepted, isFalse);
      expect(result.type, FilterResultType.tooClose);
      // The point that used to be thrown away is exactly what stop detection
      // and quality reporting need.
      expect(result.isUsableObservation, isTrue);
      expect(result.observation.timestamp, t0.add(const Duration(seconds: 1)));
      expect(result.quality, LocationQuality.good);
    });

    test('a duplicate position is still an observation', () {
      final filter = LocationFilter();
      filter.process(fix(second: 0));

      final result = filter.process(fix(second: 1));

      expect(result.type, FilterResultType.duplicate);
      expect(result.isUsableObservation, isTrue);
    });

    test('a fix too inaccurate for the route is still an observation', () {
      final filter = LocationFilter();
      filter.process(fix(second: 0));

      final result = filter.process(
        fix(second: 5, metresNorth: 100, accuracy: 28),
      );

      expect(result.accepted, isFalse);
      expect(result.type, FilterResultType.poorAccuracy);
      expect(result.isUsableObservation, isTrue);
      expect(result.quality, LocationQuality.fair);
    });

    test('a fix with no position at all is not an observation', () {
      final filter = LocationFilter();
      filter.process(fix(second: 0));

      final result = filter.process(fix(second: 5, accuracy: -1));

      expect(result.accepted, isFalse);
      expect(result.isUsableObservation, isFalse);
      expect(result.quality, LocationQuality.invalid);
    });

    test('an invalid fix does not become the baseline for the next one', () {
      final filter = LocationFilter();
      final first = filter.process(fix(second: 0));
      filter.process(fix(second: 1, metresNorth: 500, accuracy: -1));

      // The next comparison is still made against the last good point.
      expect(filter.lastAcceptedPoint?.timestamp, first.observation.timestamp);
    });

    test('a real move is accepted and becomes the new baseline', () {
      final filter = LocationFilter();
      filter.process(fix(second: 0));

      final result = filter.process(fix(second: 5, metresNorth: 60));

      expect(result.accepted, isTrue);
      expect(result.point, isNotNull);
      expect(filter.lastAcceptedPoint, result.observation);
    });

    test('an out-of-order fix is rejected but still observed', () {
      final filter = LocationFilter();
      filter.process(fix(second: 10, metresNorth: 100));

      final result = filter.process(fix(second: 5, metresNorth: 200));

      expect(result.type, FilterResultType.invalidTimestamp);
      expect(result.isUsableObservation, isTrue);
    });

    test('an implausible speed is rejected but still observed', () {
      final filter = LocationFilter();
      filter.process(fix(second: 0));

      final result = filter.process(
        fix(second: 5, metresNorth: 900, speed: 200),
      );

      expect(result.type, FilterResultType.unrealisticSpeed);
      expect(result.isUsableObservation, isTrue);
    });

    test('the first fix of a trip always starts the route', () {
      final filter = LocationFilter();

      expect(filter.process(fix(second: 0)).accepted, isTrue);

      filter.reset();
      expect(filter.lastAcceptedPoint, isNull);
      expect(filter.process(fix(second: 100)).accepted, isTrue);
    });
  });

  group('accuracy modes', () {
    test('navigation is the default and stays the recommendation', () {
      expect(
        LocationAccuracyMode.defaultMode,
        LocationAccuracyMode.navigation,
      );
      expect(
        LocationAccuracyMode.navigation.summary.toLowerCase(),
        contains('recommended'),
      );
    });

    test('an unknown stored value falls back to the default', () {
      expect(
        LocationAccuracyMode.fromName('nonsense'),
        LocationAccuracyMode.navigation,
      );
      expect(LocationAccuracyMode.fromName(null), LocationAccuracyMode.navigation);
      expect(
        LocationAccuracyMode.fromName('maximum'),
        LocationAccuracyMode.maximum,
      );
    });

    test('stricter modes filter the route less, not more', () {
      final battery = LocationAccuracyMode.batterySaving.filterSettings;
      final maximum = LocationAccuracyMode.maximum.filterSettings;

      expect(
        maximum.minMovementDistance,
        lessThan(battery.minMovementDistance),
      );
      expect(maximum.maxAccuracy, greaterThan(battery.maxAccuracy));
    });

    test('modes that need stop detection do not let the platform skip fixes', () {
      // A platform-level distance filter suppresses exactly the stationary
      // fixes a stop is made of.
      for (final mode in [
        LocationAccuracyMode.balanced,
        LocationAccuracyMode.navigation,
        LocationAccuracyMode.maximum,
      ]) {
        expect(mode.platformDistanceFilter, 0, reason: mode.name);
      }
      expect(
        LocationAccuracyMode.batterySaving.platformDistanceFilter,
        greaterThan(0),
      );
    });

    test('every mode has a label and an honest summary', () {
      for (final mode in LocationAccuracyMode.values) {
        expect(mode.label.trim(), isNotEmpty);
        expect(mode.summary.trim(), isNotEmpty);
        // No mode may claim to pick satellite systems.
        for (final claim in ['GLONASS', 'Galileo', 'BeiDou', 'satellite']) {
          expect(
            mode.summary.toLowerCase(),
            isNot(contains(claim.toLowerCase())),
            reason: '${mode.name} must not promise $claim',
          );
        }
      }
    });
  });
}
