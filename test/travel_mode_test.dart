import 'package:car_tracker/core/location/accuracy_mode.dart';
import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the model', () {
    test('car is the default, because that is what the app recorded', () {
      expect(TravelMode.defaultMode, TravelMode.car);
      expect(TravelMode.fromName(null), TravelMode.car);
      expect(TravelMode.fromName('nonsense'), TravelMode.car);
    });

    test('every mode survives being written and read back', () {
      for (final mode in TravelMode.values) {
        expect(TravelMode.fromName(mode.name), mode, reason: mode.name);
      }
    });

    test('"never recorded" is kept apart from "car"', () {
      // fromName answers "what should the app do"; tryFromName answers "what
      // does this row actually say". A trip that predates travel modes has no
      // mode, which is not the same fact as a trip recorded as a drive.
      expect(TravelMode.tryFromName(null), isNull);
      expect(TravelMode.tryFromName('nonsense'), isNull);
      expect(TravelMode.tryFromName('car'), TravelMode.car);
    });

    test('all four modes are presentable', () {
      expect(TravelMode.values, hasLength(4));

      for (final mode in TravelMode.values) {
        expect(mode.label, isNotEmpty, reason: mode.name);
        expect(mode.shortLabel, isNotEmpty, reason: mode.name);
        expect(mode.description, isNotEmpty, reason: mode.name);
      }
    });

    test('each mode announces itself and its state', () {
      expect(
        TravelMode.car.semanticLabel(isSelected: true),
        'Travel mode, Car, selected',
      );
      expect(
        TravelMode.walking.semanticLabel(isSelected: false),
        'Travel mode, Walking, not selected',
      );
    });

    test('no two modes share an icon or a short label', () {
      final icons = TravelMode.values.map((m) => m.icon).toSet();
      final labels = TravelMode.values.map((m) => m.shortLabel).toSet();

      expect(icons, hasLength(TravelMode.values.length));
      expect(labels, hasLength(TravelMode.values.length));
    });
  });

  group('the profiles', () {
    test('speed ceilings rise with the vehicle', () {
      // The ordering is the whole point: a walk that permits train speeds is
      // not filtering anything, and a train held to car speeds rejects real
      // travel.
      expect(
        TravelMode.walking.profile.maxSpeed,
        lessThan(TravelMode.cycling.profile.maxSpeed),
      );
      expect(
        TravelMode.cycling.profile.maxSpeed,
        lessThan(TravelMode.car.profile.maxSpeed),
      );
      expect(
        TravelMode.car.profile.maxSpeed,
        lessThan(TravelMode.train.profile.maxSpeed),
      );
    });

    test('a train tolerates high-speed rail', () {
      // 300 km/h.
      expect(TravelMode.train.profile.maxSpeed, greaterThanOrEqualTo(83.0));
    });

    test('walking is sensitive to shorter movements than driving', () {
      expect(
        TravelMode.walking.profile.movementScale,
        lessThan(TravelMode.cycling.profile.movementScale),
      );
      expect(
        TravelMode.cycling.profile.movementScale,
        lessThan(TravelMode.car.profile.movementScale),
      );
    });

    test('stop thresholds scale with the vehicle too', () {
      for (final mode in TravelMode.values) {
        expect(
          mode.profile.stationarySpeed,
          lessThan(mode.profile.movingSpeed),
          reason: '${mode.name} has no dead band, so its state can flap',
        );
      }

      expect(
        TravelMode.walking.profile.stationarySpeed,
        lessThan(TravelMode.car.profile.stationarySpeed),
      );
      expect(
        TravelMode.train.profile.movingSpeed,
        greaterThan(TravelMode.car.profile.movingSpeed),
      );
    });

    test('a pedestrian can orient the map, which a car gate would prevent', () {
      // The car figure is 2 m/s — 7.2 km/h, faster than anyone walks.
      expect(TravelMode.walking.profile.minimumBearingSpeed, lessThan(2.0));
      expect(TravelMode.cycling.profile.minimumBearingSpeed, lessThan(2.0));
      expect(TravelMode.car.profile.minimumBearingSpeed, 2.0);
      // Conservative at stations, where a course at crawling pace is noise.
      expect(
        TravelMode.train.profile.minimumBearingSpeed,
        greaterThan(TravelMode.car.profile.minimumBearingSpeed),
      );
    });

    test('the platform is told what kind of motion to expect', () {
      final types = {
        for (final mode in TravelMode.values) mode: mode.profile.activityType,
      };

      expect(types[TravelMode.walking], isNot(types[TravelMode.car]));
      expect(types[TravelMode.train], isNot(types[TravelMode.car]));
    });
  });

  group('tuning the filter', () {
    const base = FilterSettings();

    test('car changes nothing at all', () {
      // The baseline this app has always used. Any drift here is a change to
      // how every existing drive would now be recorded.
      final tuned = TravelMode.car.profile.tune(base);

      expect(tuned.maxSpeed, base.maxSpeed);
      expect(tuned.minMovementDistance, base.minMovementDistance);
      expect(tuned.impliedSpeedSlack, base.impliedSpeedSlack);
      expect(tuned.maxAccuracy, base.maxAccuracy);
      expect(tuned.accuracyMovementFactor, base.accuracyMovementFactor);
      expect(tuned.minTimeBetweenPoints, base.minTimeBetweenPoints);
    });

    test('no mode touches accuracy limits or the uncertainty rule', () {
      // Those are properties of the sensor and of GPS geometry. Neither
      // changes because the user got on a bicycle, and loosening them per mode
      // is how a filter quietly stops filtering.
      for (final mode in TravelMode.values) {
        final tuned = mode.profile.tune(base);

        expect(tuned.maxAccuracy, base.maxAccuracy, reason: mode.name);
        expect(
          tuned.accuracyMovementFactor,
          base.accuracyMovementFactor,
          reason: mode.name,
        );
      }
    });

    test('the accuracy mode still decides the baseline stride', () {
      // Composition, not replacement: Battery Saving keeps taking coarser
      // steps than Maximum in every travel mode.
      final saving = LocationAccuracyMode.batterySaving.filterSettings;
      final maximum = LocationAccuracyMode.maximum.filterSettings;

      final walkSaving = TravelMode.walking.profile.tune(saving);
      final walkMaximum = TravelMode.walking.profile.tune(maximum);

      expect(
        walkMaximum.minMovementDistance,
        lessThan(walkSaving.minMovementDistance),
      );
      expect(
        walkSaving.minMovementDistance,
        lessThan(saving.minMovementDistance),
        reason: 'walking should still tighten whatever it is given',
      );
      expect(walkSaving.maxAccuracy, saving.maxAccuracy);
    });

    test('slack is scaled to the vehicle, not left at the car figure', () {
      // 5 m/s of slack is nothing against a car and is most of a walking
      // pace, so leaving it alone would disable the implied-speed check for
      // pedestrians entirely.
      expect(
        TravelMode.walking.profile.tune(base).impliedSpeedSlack,
        lessThan(base.impliedSpeedSlack),
      );
      expect(
        TravelMode.train.profile.tune(base).impliedSpeedSlack,
        greaterThan(base.impliedSpeedSlack),
      );
    });
  });
}
