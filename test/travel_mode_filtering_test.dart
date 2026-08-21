import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/services/trip/stop_detector.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime t0 = DateTime.utc(2026, 8, 20, 10, 0, 0);

const double metresPerDegree = 111190.0;

LocationPoint fix({
  double second = 0,
  double north = 0,
  double accuracy = 3,
  double speed = 1.0,
}) {
  return LocationPoint(
    latitude: north / metresPerDegree,
    longitude: 0,
    altitude: 10,
    speed: speed,
    bearing: 0,
    accuracy: accuracy,
    verticalAccuracy: 4,
    timestamp: t0.add(Duration(milliseconds: (second * 1000).round())),
  );
}

/// A filter configured for one travel mode over the default accuracy mode.
LocationFilter filterFor(TravelMode mode) =>
    LocationFilter(settings: mode.profile.tune(const FilterSettings()));

/// Feeds a first fix so the next one is judged against something.
FilterResultType secondFix(TravelMode mode, LocationPoint point) {
  final filter = filterFor(mode)..process(fix());
  return filter.process(point).type;
}

/// A detector for one mode, honouring a user-chosen stop duration.
StopDetector detectorFor(TravelMode mode, {Duration? threshold}) {
  return StopDetector.forTravel(
    tripId: 1,
    profile: mode.profile,
    minimumStopDuration: threshold ?? const Duration(minutes: 2),
  );
}

void main() {
  group('legitimate movement is accepted in each mode', () {
    test('a walking pace step joins the route on foot', () {
      // 4 m in 4 s at 1 m/s: an ordinary walking stride between fixes.
      final point = fix(second: 4, north: 4, speed: 1.0);

      expect(secondFix(TravelMode.walking, point), FilterResultType.accepted);
    });

    test('the same step is below a car’s notice', () {
      // Not a failure of the car profile — 4 m is inside the drift a parked
      // car produces, which is exactly why the car threshold is 5 m.
      final point = fix(second: 4, north: 4, speed: 1.0);

      expect(secondFix(TravelMode.car, point), FilterResultType.tooClose);
    });

    test('a fast descent on a bicycle is travel, not a jump', () {
      // 15 m/s over 2 s = 30 m.
      final point = fix(second: 2, north: 30, speed: 15.0);

      expect(secondFix(TravelMode.cycling, point), FilterResultType.accepted);
    });

    test('rail speed is accepted on a train', () {
      // 80 m/s (288 km/h) over 5 s = 400 m.
      final point = fix(second: 5, north: 400, speed: 80.0);

      expect(secondFix(TravelMode.train, point), FilterResultType.accepted);
    });

    test('rail speed is rejected as impossible for a car', () {
      // The car ceiling is 70 m/s, so this is the case the old single profile
      // got wrong: a real journey thrown away.
      final point = fix(second: 5, north: 400, speed: 80.0);

      expect(
        secondFix(TravelMode.car, point),
        FilterResultType.unrealisticSpeed,
      );
    });
  });

  group('implausible movement is still rejected', () {
    test('a car-speed jump is impossible on foot', () {
      // 30 m in 2 s = 15 m/s, with the fix claiming a 6 m/s run.
      final point = fix(second: 2, north: 30, speed: 6.0);

      expect(
        secondFix(TravelMode.walking, point),
        FilterResultType.implausibleJump,
      );
      // The same displacement is unremarkable in a car, which is the whole
      // reason the ceiling has to be per-mode.
      expect(secondFix(TravelMode.car, point), FilterResultType.accepted);
    });

    test('a train-speed jump is impossible on a bicycle', () {
      final point = fix(second: 5, north: 400, speed: 80.0);

      expect(
        secondFix(TravelMode.cycling, point),
        FilterResultType.unrealisticSpeed,
      );
    });

    test('no mode accepts a genuine teleport', () {
      // 5 km in one second, whatever the vehicle.
      final point = fix(second: 1, north: 5000, speed: 1.0);

      for (final mode in TravelMode.values) {
        expect(
          secondFix(mode, point),
          FilterResultType.implausibleJump,
          reason: mode.name,
        );
      }
    });

    test('no mode believes movement smaller than its own uncertainty', () {
      // 12 m apart, but each fix could be anywhere in an 18 m circle — still
      // inside the accuracy limit, so this is the uncertainty rule talking
      // and not the accuracy gate.
      final point = fix(second: 5, north: 12, accuracy: 18, speed: 1.0);

      for (final mode in TravelMode.values) {
        final filter = filterFor(mode)..process(fix(accuracy: 18));
        expect(
          filter.process(point).type,
          FilterResultType.uncertainMovement,
          reason: mode.name,
        );
      }
    });

    test('a rejected fix is still a usable observation in every mode', () {
      // The thing that used to make stationary time disappear: a fix kept out
      // of the route is not a fix thrown away.
      final point = fix(second: 4, north: 1, speed: 0.2);

      for (final mode in TravelMode.values) {
        final filter = filterFor(mode)..process(fix());
        final result = filter.process(point);

        expect(result.accepted, isFalse, reason: mode.name);
        expect(result.isUsableObservation, isTrue, reason: mode.name);
      }
    });
  });

  group('stop detection follows the vehicle', () {
    /// Feeds [seconds] of fixes at one speed and reports the events.
    List<StopEvent> stand(
      StopDetector detector, {
      required double speed,
      required int seconds,
      double north = 0,
    }) {
      final events = <StopEvent>[];
      for (var s = 0; s <= seconds; s += 5) {
        final event = detector.observe(
          fix(second: s.toDouble(), north: north, speed: speed),
        );
        if (event != null) events.add(event);
      }
      return events;
    }

    test('a car idling at 0.5 m/s is standing still', () {
      final events = stand(
        detectorFor(TravelMode.car),
        speed: 0.5,
        seconds: 200,
      );

      expect(events.first.kind, StopEventKind.opened);
    });

    test('a walker at the same speed is walking, not stopped', () {
      // 0.5 m/s is 1.8 km/h — a slow walk, and nothing a pedestrian tracker
      // should be recording as a stop.
      final events = stand(
        detectorFor(TravelMode.walking),
        speed: 0.5,
        seconds: 200,
      );

      expect(events, isEmpty);
    });

    test('a walker actually standing still is stopped', () {
      final events = stand(
        detectorFor(TravelMode.walking),
        speed: 0.1,
        seconds: 200,
      );

      expect(events.first.kind, StopEventKind.opened);
    });

    test('normal train motion is never read as a stop', () {
      for (final speed in [8.0, 25.0, 70.0]) {
        final events = stand(
          detectorFor(TravelMode.train),
          speed: speed,
          seconds: 600,
        );

        expect(events, isEmpty, reason: '${speed}m/s read as a stop');
      }
    });

    test('a train standing at a platform is a stop', () {
      final events = stand(
        detectorFor(TravelMode.train),
        speed: 0.0,
        seconds: 300,
      );

      expect(events.first.kind, StopEventKind.opened);
    });

    test('a train tolerates more platform drift than a car', () {
      expect(
        TravelMode.train.profile.minimumDriftTolerance,
        greaterThan(TravelMode.car.profile.minimumDriftTolerance),
      );
    });
  });

  group('the user’s automatic stop threshold is untouched', () {
    /// The shortest stationary run that produces a stop, to the nearest 5 s.
    int? opensAfter(TravelMode mode, Duration threshold) {
      final detector = detectorFor(mode, threshold: threshold);

      for (var s = 0; s <= 3600; s += 5) {
        final event = detector.observe(fix(second: s.toDouble(), speed: 0.0));
        if (event?.kind == StopEventKind.opened) return s;
      }
      return null;
    }

    test('every mode waits exactly as long as the user asked', () {
      // The travel mode changes what standing still looks like. How long it
      // has to last is the user's setting, and no mode may shorten or extend
      // it.
      for (final threshold in [
        const Duration(seconds: 45),
        const Duration(minutes: 2),
        const Duration(minutes: 10),
      ]) {
        for (final mode in TravelMode.values) {
          expect(
            opensAfter(mode, threshold),
            threshold.inSeconds,
            reason: '${mode.name} at ${threshold.inSeconds}s',
          );
        }
      }
    });

    test('a mode cannot smuggle in a duration of its own', () {
      for (final mode in TravelMode.values) {
        final detector = StopDetector.forTravel(
          tripId: 1,
          profile: mode.profile,
          minimumStopDuration: const Duration(seconds: 90),
        );

        expect(
          detector.minimumStopDuration,
          const Duration(seconds: 90),
          reason: mode.name,
        );
      }
    });
  });

  group('the driving baseline is unchanged', () {
    test('car settings match the untuned defaults exactly', () {
      const untuned = FilterSettings();
      final car = TravelMode.car.profile.tune(untuned);

      expect(car.maxSpeed, untuned.maxSpeed);
      expect(car.minMovementDistance, untuned.minMovementDistance);
      expect(car.impliedSpeedSlack, untuned.impliedSpeedSlack);
      expect(car.impliedSpeedFactor, untuned.impliedSpeedFactor);
    });

    test('a car detector matches the class defaults exactly', () {
      final car = detectorFor(TravelMode.car);

      expect(car.stationarySpeed, StopDetector.defaultStationarySpeed);
      expect(car.movingSpeed, StopDetector.defaultMovingSpeed);
      expect(
        car.minimumDriftTolerance,
        StopDetector.defaultMinimumDriftTolerance,
      );
    });
  });
}
