import 'package:car_tracker/core/orientation/map_orientation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

final DateTime t0 = DateTime.utc(2026, 8, 14, 10, 0, 0);

/// A controller with a clock the test drives, so bearing staleness is testable
/// without waiting five seconds.
({MapOrientationController controller, void Function(Duration) advance})
build() {
  var now = t0;
  final controller = MapOrientationController(now: () => now);
  return (controller: controller, advance: (d) => now = now.add(d));
}

/// Drives the bearing to a value, past the smoothing.
void settleBearing(
  MapOrientationController controller,
  double degrees, {
  DateTime? at,
}) {
  for (var i = 0; i < 30; i++) {
    controller.updateMovement(bearingDegrees: degrees, speed: 15, at: at ?? t0);
  }
}

void main() {
  group('angle maths', () {
    test('normalises any angle into a single turn', () {
      expect(MapOrientationController.normalizeDegrees(0), 0);
      expect(MapOrientationController.normalizeDegrees(360), 0);
      expect(MapOrientationController.normalizeDegrees(370), 10);
      expect(MapOrientationController.normalizeDegrees(-10), 350);
      expect(MapOrientationController.normalizeDegrees(-370), 350);
    });

    test('359 to 1 is a two degree turn, not a 358 degree one', () {
      expect(MapOrientationController.angleDelta(359, 1), 2);
      expect(MapOrientationController.angleDelta(1, 359), -2);
      expect(MapOrientationController.angleDelta(10, 20), 10);
      expect(MapOrientationController.angleDelta(350, 10), 20);
    });

    test('blending crosses zero the short way', () {
      // Halfway from 350 to 10 is 0, not 180.
      expect(
        MapOrientationController.blendDegrees(350, 10, 0.5),
        closeTo(0, 0.0001),
      );
      expect(
        MapOrientationController.blendDegrees(10, 350, 0.5),
        closeTo(0, 0.0001),
      );
    });
  });

  group('default state', () {
    test('the map follows the vehicle from the start', () {
      final (:controller, :advance) = build();

      expect(controller.isFollowing, isTrue);
      expect(controller.source, OrientationSource.north);
      expect(controller.mapRotation, 0);
    });

    test('north-up until the phone reports a heading', () {
      final (:controller, :advance) = build();

      // No magnetometer, or none yet: the map must not guess.
      expect(controller.hasCompassHeading, isFalse);
      expect(controller.source, OrientationSource.north);
      expect(controller.markerBearing, isNull);
    });

    test('there is no compass-link concept left to turn on', () {
      // Guards the removal: the map orients itself from following plus what is
      // being tracked, and nothing else may be layered on top.
      expect(OrientationSource.values, [
        OrientationSource.north,
        OrientationSource.compass,
        OrientationSource.movement,
        OrientationSource.manual,
      ]);
    });
  });

  group('not tracking: the phone heading steers the map', () {
    test('the first reading is adopted, and the map turns with it', () {
      final (:controller, :advance) = build();

      controller.updateCompass(90);

      expect(controller.source, OrientationSource.compass);
      expect(controller.headingUp, 90);
      // Verified against flutter_map: rotation is the negation of the bearing
      // shown at the top of the screen.
      expect(controller.mapRotation, 270);
    });

    test('later readings are smoothed rather than snapped', () {
      final (:controller, :advance) = build();

      controller.updateCompass(0);
      controller.updateCompass(90);

      // A single noisy magnetometer sample must not swing the whole map.
      expect(controller.compassHeading, greaterThan(0));
      expect(controller.compassHeading, lessThan(90));
    });

    test('smoothing takes the short way across zero', () {
      final (:controller, :advance) = build();

      controller.updateCompass(350);
      for (var i = 0; i < 40; i++) {
        controller.updateCompass(10);
      }

      expect(controller.compassHeading, closeTo(10, 0.5));
    });

    test('a silent compass is not treated as a lost one', () {
      final (:controller, :advance) = build();
      controller.updateCompass(90);

      // The heading stream only emits on change, so a phone held still sends
      // nothing. Expiring the heading here would swing the map back to north
      // while the user watched.
      advance(const Duration(minutes: 10));

      expect(controller.source, OrientationSource.compass);
      expect(controller.headingUp, 90);
    });

    test('a non-finite reading is ignored', () {
      final (:controller, :advance) = build();

      controller.updateCompass(double.nan);

      expect(controller.hasCompassHeading, isFalse);
      expect(controller.source, OrientationSource.north);
    });
  });

  group('movement bearing', () {
    test('is ignored below the speed floor', () {
      final (:controller, :advance) = build();
      controller.setTracking(true);

      controller.updateMovement(bearingDegrees: 90, speed: 0.4, at: t0);

      expect(controller.movementBearing, isNull);
      expect(controller.source, OrientationSource.north);
    });

    test('a negative course is discarded rather than treated as north', () {
      final (:controller, :advance) = build();
      controller.setTracking(true);

      controller.updateMovement(bearingDegrees: -1, speed: 20, at: t0);

      expect(controller.movementBearing, isNull);
    });

    test('is smoothed rather than snapped', () {
      final (:controller, :advance) = build();
      controller.setTracking(true);

      controller.updateMovement(bearingDegrees: 0, speed: 15, at: t0);
      controller.updateMovement(bearingDegrees: 90, speed: 15, at: t0);

      // One noisy reading must not swing the map a quarter turn.
      expect(controller.movementBearing, lessThan(90));
      expect(controller.movementBearing, greaterThan(0));
    });

    test('smoothing takes the short way across zero', () {
      final (:controller, :advance) = build();
      controller.setTracking(true);

      settleBearing(controller, 355);
      controller.updateMovement(bearingDegrees: 5, speed: 15, at: t0);

      final bearing = controller.movementBearing!;
      // Somewhere between 355 and 5 going forwards, never out near 180.
      expect(bearing > 350 || bearing < 10, isTrue, reason: 'was $bearing');
    });

    test('a stale bearing is no longer trusted as fresh', () {
      final (:controller, :advance) = build();
      controller.setTracking(true);
      settleBearing(controller, 90);

      advance(
        MapOrientationController.bearingFreshness + const Duration(seconds: 1),
      );

      expect(controller.movementBearing, isNull);
    });

    test('but the map holds it rather than swinging away mid-recording', () {
      final (:controller, :advance) = build();
      controller.updateCompass(180);
      controller.setTracking(true);
      settleBearing(controller, 90);

      advance(
        MapOrientationController.bearingFreshness + const Duration(seconds: 1),
      );

      // A few seconds without a course is an ordinary GPS gap. Turning the
      // map to the phone heading — or to north — would be a bigger lie than
      // a slightly old bearing.
      expect(controller.source, OrientationSource.movement);
      expect(controller.headingUp, closeTo(90, 0.001));
    });

    test('holds its last heading while the car waits at a light', () {
      final (:controller, :advance) = build();
      controller.setTracking(true);
      settleBearing(controller, 90);

      // Slowing to a stop: readings arrive but carry no usable course.
      controller.updateMovement(bearingDegrees: 200, speed: 0.1, at: t0);

      expect(controller.movementBearing, closeTo(90, 0.001));
      // And the car on screen keeps pointing the way it was going.
      expect(controller.markerBearing, closeTo(90, 0.001));
    });
  });

  group('confidence-aware travel heading', () {
    void walkingFix(
      MapOrientationController controller, {
      required int second,
      double north = 0,
      double east = 0,
      double speed = 1.4,
      double bearing = 180,
      double bearingAccuracy = 60,
    }) {
      controller.updateMovement(
        bearingDegrees: bearing,
        speed: speed,
        at: t0.add(Duration(seconds: second)),
        bearingAccuracy: bearingAccuracy,
        position: LatLng(north / 111195, east / 111195),
        horizontalAccuracy: 5,
      );
    }

    test('one confident walking fix can confirm a sharp turn', () {
      final controller = build().controller;
      controller.setMinimumBearingSpeed(0.7);
      controller.setTracking(true);
      controller.updateCompass(180);
      walkingFix(controller, second: 0, bearing: 0, bearingAccuracy: 8);
      walkingFix(controller, second: 1, bearing: 4, bearingAccuracy: 8);
      expect(controller.markerBearing, 0);

      walkingFix(controller, second: 2, bearing: 90, bearingAccuracy: 8);
      expect(controller.markerBearing, 90);
      expect(controller.mapRotation, 270);

      // A late fix cannot undo the confirmed turn.
      walkingFix(controller, second: 1, bearing: 0, bearingAccuracy: 8);
      expect(controller.markerBearing, 90);
    });

    test(
      'uncertain bearings defer to consistent movement over three fixes',
      () {
        final controller = build().controller;
        controller.setMinimumBearingSpeed(0.7);
        controller.setTracking(true);

        walkingFix(controller, second: 0, bearingAccuracy: 0);
        walkingFix(controller, second: 2, east: 4);
        expect(controller.markerBearing, isNull);

        walkingFix(controller, second: 4, east: 8);
        expect(controller.markerBearing, closeTo(90, 0.01));

        // Stopping clears the displacement window and holds the last course.
        walkingFix(
          controller,
          second: 5,
          east: 8,
          speed: 0,
          bearingAccuracy: 3,
        );
        walkingFix(controller, second: 7, east: 8, north: -8);
        expect(controller.markerBearing, closeTo(90, 0.01));
      },
    );

    test('a single sideways jump cannot override a known course', () {
      final controller = build().controller;
      controller.setMinimumBearingSpeed(0.7);
      controller.setTracking(true);
      walkingFix(controller, second: 0, bearing: 0, bearingAccuracy: 8);
      walkingFix(controller, second: 2, north: 4);
      walkingFix(controller, second: 4, north: 4, east: 20);
      expect(controller.markerBearing, 0);
    });
  });

  group('precedence', () {
    test('the phone heading cannot steer the map during a recording', () {
      final (:controller, :advance) = build();
      controller.setTracking(true);

      // No course yet — the car has not moved. Even so the compass must not
      // take over: the handset moving around the cabin is not the car turning.
      for (var i = 0; i < 20; i++) {
        controller.updateCompass(270);
      }

      expect(controller.source, OrientationSource.north);
      expect(controller.mapRotation, 0);
    });

    test('movement outranks the phone heading while tracking', () {
      final (:controller, :advance) = build();

      controller.updateCompass(180);
      controller.setTracking(true);
      settleBearing(controller, 90);

      expect(controller.source, OrientationSource.movement);
      expect(controller.headingUp, closeTo(90, 0.001));
    });

    test('turning the phone while driving does not turn the car', () {
      final (:controller, :advance) = build();
      controller.setTracking(true);
      settleBearing(controller, 90);

      final before = controller.markerBearing;
      for (var i = 0; i < 20; i++) {
        controller.updateCompass(270);
      }

      expect(controller.markerBearing, before);
      expect(controller.headingUp, closeTo(90, 0.001));
      expect(controller.source, OrientationSource.movement);
    });

    test('the phone heading takes over again when tracking ends', () {
      final (:controller, :advance) = build();

      controller.updateCompass(180);
      controller.setTracking(true);
      settleBearing(controller, 90);

      controller.setTracking(false);

      expect(controller.source, OrientationSource.compass);
      expect(controller.headingUp, 180);
      expect(controller.movementBearing, isNull);
      // The drive's last bearing must not linger on the marker either.
      expect(controller.markerBearing, 180);
    });

    test('with no compass at all, ending a trip returns the map to north', () {
      final (:controller, :advance) = build();

      controller.setTracking(true);
      settleBearing(controller, 90);
      controller.setTracking(false);

      expect(controller.source, OrientationSource.north);
      expect(controller.mapRotation, 0);
    });

    test('a bearing arriving before tracking starts does not rotate', () {
      final (:controller, :advance) = build();

      settleBearing(controller, 90);

      expect(controller.source, OrientationSource.north);
    });
  });

  group('following', () {
    test('panning hands the camera to the user', () {
      final (:controller, :advance) = build();
      controller.updateCompass(90);

      controller.stopFollowing();

      expect(controller.isFollowing, isFalse);
      expect(controller.source, OrientationSource.manual);
      // Null means "leave the camera alone", which is what stops the map
      // fighting the gesture.
      expect(controller.mapRotation, isNull);
    });

    test('the vehicle keeps its real direction while the map stays put', () {
      final (:controller, :advance) = build();
      controller.setTracking(true);
      settleBearing(controller, 90);
      controller.stopFollowing();

      settleBearing(controller, 180);

      // The camera is the user's, but the car still points where it is going.
      expect(controller.mapRotation, isNull);
      expect(controller.markerBearing, closeTo(180, 0.001));
    });

    test('recentring resumes following and the orientation with it', () {
      final (:controller, :advance) = build();
      controller.updateCompass(90);
      controller.stopFollowing();

      controller.recenter();

      expect(controller.isFollowing, isTrue);
      expect(controller.source, OrientationSource.compass);
      expect(controller.mapRotation, 270);
    });

    test('recentring during a trip resumes the movement bearing', () {
      final (:controller, :advance) = build();
      controller.updateCompass(180);
      controller.setTracking(true);
      settleBearing(controller, 90);
      controller.stopFollowing();

      controller.recenter();

      expect(controller.source, OrientationSource.movement);
      expect(controller.headingUp, closeTo(90, 0.001));
    });

    test('each change notifies once, and a no-op notifies not at all', () {
      final (:controller, :advance) = build();
      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.stopFollowing();
      expect(notifications, 1);

      controller.stopFollowing();
      expect(notifications, 1, reason: 'already stopped');

      controller.recenter();
      expect(notifications, 2);

      controller.recenter();
      expect(notifications, 2, reason: 'already following');
    });
  });

  group('marker rotation', () {
    test('is the true bearing, with no correction for map rotation', () {
      final (:controller, :advance) = build();
      controller.setTracking(true);
      settleBearing(controller, 90);

      // flutter_map rotates the marker layer with the camera, so the marker
      // must not subtract the rotation a second time.
      expect(controller.markerBearing, closeTo(90, 0.001));
      expect(controller.mapRotation, closeTo(270, 0.001));
    });

    test('camera and marker cancel out, leaving the car pointing up', () {
      final (:controller, :advance) = build();
      controller.setTracking(true);
      settleBearing(controller, 137);

      // What the user sees: marker angle within the layer, plus the layer's
      // own rotation, is zero — straight up the screen.
      final onScreen = MapOrientationController.normalizeDegrees(
        controller.markerBearing! + controller.mapRotation!,
      );
      expect(onScreen, closeTo(0, 0.001));
    });

    test('and the same holds for the phone heading when not tracking', () {
      final (:controller, :advance) = build();
      controller.updateCompass(215);

      final onScreen = MapOrientationController.normalizeDegrees(
        controller.markerBearing! + controller.mapRotation!,
      );
      expect(onScreen, closeTo(0, 0.001));
    });

    test('follows the phone heading when no trip is running', () {
      final (:controller, :advance) = build();

      controller.updateCompass(45);

      expect(controller.markerBearing, 45);
    });

    test('is null before any trustworthy course, so it cannot jitter', () {
      final (:controller, :advance) = build();
      controller.setTracking(true);

      controller.updateMovement(bearingDegrees: 137, speed: 0.2, at: t0);

      expect(controller.markerBearing, isNull);
    });
  });

  group('the tracking setting moves the bearing gate', () {
    test('defaults to the original threshold', () {
      final controller = build().controller;

      expect(
        controller.activeMinimumBearingSpeed,
        MapOrientationController.minimumBearingSpeed,
      );
    });

    test('a slow course is ignored at the default threshold', () {
      final controller = build().controller;

      // 1.2 m/s is 4.3 km/h. In a car that is noise from a standstill.
      controller.updateMovement(bearingDegrees: 90, speed: 1.2, at: t0);

      expect(controller.movementBearing, isNull);
    });

    test('a lower threshold accepts a slow course', () {
      final controller = build().controller..setMinimumBearingSpeed(0.7);

      controller.updateMovement(bearingDegrees: 90, speed: 1.2, at: t0);

      expect(controller.movementBearing, isNotNull);
    });

    test('a higher threshold rejects a crawling course', () {
      final controller = build().controller..setMinimumBearingSpeed(3);

      // A course at crawling pace out of a station is not a direction.
      controller.updateMovement(bearingDegrees: 90, speed: 2.5, at: t0);
      expect(controller.movementBearing, isNull);

      controller.updateMovement(bearingDegrees: 90, speed: 20, at: t0);
      expect(controller.movementBearing, isNotNull);
    });

    test('changing the threshold keeps the bearing already established', () {
      final controller = build().controller;
      settleBearing(controller, 90);

      controller.setMinimumBearingSpeed(0.7);

      // The vehicle did not turn because the user tapped a segment.
      expect(controller.movementBearing, closeTo(90, 1));
    });

    test(
      'changing the threshold does not disturb following or the compass',
      () {
        final controller = build().controller;
        controller.updateCompass(45);
        controller.stopFollowing();

        controller.setMinimumBearingSpeed(1.5);

        expect(controller.isFollowing, isFalse);
        expect(controller.compassHeading, closeTo(45, 0.5));
        expect(controller.mapRotation, isNull);

        controller.recenter();
        expect(controller.isFollowing, isTrue);
        expect(controller.source, OrientationSource.compass);
      },
    );

    test('setting the same threshold twice notifies once', () {
      final controller = build().controller;
      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.setMinimumBearingSpeed(3);
      controller.setMinimumBearingSpeed(3);

      expect(notifications, 1);
    });
  });
}
