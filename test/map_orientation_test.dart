import 'package:car_tracker/core/orientation/map_orientation.dart';
import 'package:flutter_test/flutter_test.dart';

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
    controller.updateMovement(
      bearingDegrees: degrees,
      speed: 15,
      at: at ?? t0,
    );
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
    test('compass and map are independent until linked', () {
      final (:controller, :advance) = build();

      controller.updateCompass(90);

      expect(controller.compassLinked, isFalse);
      expect(controller.source, OrientationSource.north);
      expect(controller.mapRotation, 0);
      // The dial still tracks the phone even while the map ignores it.
      expect(controller.compassHeading, 90);
    });
  });

  group('compass linking', () {
    test('tapping links, and the map follows the phone', () {
      final (:controller, :advance) = build();

      expect(controller.toggleCompassLink(), isTrue);
      controller.updateCompass(90);

      expect(controller.source, OrientationSource.compass);
      expect(controller.headingUp, 90);
      // Verified against flutter_map: rotation is the negation of the bearing
      // shown at the top of the screen.
      expect(controller.mapRotation, 270);
    });

    test('tapping again unlinks and returns the map to north', () {
      final (:controller, :advance) = build();

      controller.toggleCompassLink();
      controller.updateCompass(90);
      expect(controller.toggleCompassLink(), isFalse);

      expect(controller.source, OrientationSource.north);
      expect(controller.mapRotation, 0);
    });

    test('linking notifies listeners', () {
      final (:controller, :advance) = build();
      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.toggleCompassLink();

      expect(notifications, 1);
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

    test('a stale bearing stops steering the map', () {
      final (:controller, :advance) = build();
      controller.setTracking(true);
      settleBearing(controller, 90);

      expect(controller.source, OrientationSource.movement);

      advance(MapOrientationController.bearingFreshness +
          const Duration(seconds: 1));

      expect(controller.movementBearing, isNull);
      expect(controller.source, OrientationSource.north);
    });

    test('holds its last heading while the car waits at a light', () {
      final (:controller, :advance) = build();
      controller.setTracking(true);
      settleBearing(controller, 90);

      // Slowing to a stop: readings arrive but carry no usable course.
      controller.updateMovement(bearingDegrees: 200, speed: 0.1, at: t0);

      expect(controller.movementBearing, closeTo(90, 0.001));
    });
  });

  group('precedence', () {
    test('movement outranks a linked compass while tracking', () {
      final (:controller, :advance) = build();

      controller.toggleCompassLink();
      controller.updateCompass(180);
      controller.setTracking(true);
      settleBearing(controller, 90);

      expect(controller.source, OrientationSource.movement);
      expect(controller.headingUp, closeTo(90, 0.001));
      // Still linked; it is simply outranked for now.
      expect(controller.compassLinked, isTrue);
    });

    test('the compass takes over again when tracking ends', () {
      final (:controller, :advance) = build();

      controller.toggleCompassLink();
      controller.updateCompass(180);
      controller.setTracking(true);
      settleBearing(controller, 90);

      controller.setTracking(false);

      expect(controller.source, OrientationSource.compass);
      expect(controller.headingUp, 180);
      expect(controller.movementBearing, isNull);
    });

    test('an unlinked compass returns the map to north when tracking ends', () {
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

    test('is null before any trustworthy course, so it cannot jitter', () {
      final (:controller, :advance) = build();
      controller.setTracking(true);

      controller.updateMovement(bearingDegrees: 137, speed: 0.2, at: t0);

      expect(controller.markerBearing, isNull);
    });
  });
}
