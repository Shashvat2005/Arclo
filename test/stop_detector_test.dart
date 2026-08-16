import 'package:car_tracker/core/location/location_quality.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/services/trip/stop_detector.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime t0 = DateTime.utc(2026, 8, 14, 10, 0, 0);

/// Roughly metres of latitude, so a drift can be expressed in metres.
const double metresPerDegree = 111190.0;

LocationPoint fix({
  required int second,
  double speed = 0,
  double metresNorth = 0,
  double accuracy = 6,
  double bearing = 90,
}) {
  return LocationPoint(
    latitude: metresNorth / metresPerDegree,
    longitude: 0,
    altitude: 10,
    speed: speed,
    bearing: bearing,
    accuracy: accuracy,
    verticalAccuracy: 5,
    timestamp: t0.add(Duration(seconds: second)),
  );
}

/// Feeds a run of stationary fixes and returns every event they produced.
List<StopEvent> stationary(
  StopDetector detector, {
  required int fromSecond,
  required int toSecond,
  int everySeconds = 10,
  double accuracy = 6,
  double metresNorth = 0,
}) {
  final events = <StopEvent>[];
  for (var s = fromSecond; s <= toSecond; s += everySeconds) {
    final event = detector.observe(
      fix(second: s, accuracy: accuracy, metresNorth: metresNorth),
    );
    if (event != null) events.add(event);
  }
  return events;
}

void main() {
  group('threshold', () {
    test('a short wait never becomes a stop', () {
      final detector = StopDetector(tripId: 1);

      // 90 seconds at a light, then away again. Under the 2 minute default.
      final events = stationary(detector, fromSecond: 0, toSecond: 90);
      events.addAll([
        detector.observe(fix(second: 100, speed: 12, metresNorth: 40)),
      ].nonNulls);

      expect(events, isEmpty);
      expect(detector.hasOpenStop, isFalse);
    });

    test('outlasting the threshold opens a stop', () {
      final detector = StopDetector(tripId: 1);

      final events = stationary(detector, fromSecond: 0, toSecond: 130);

      expect(events.map((e) => e.kind), contains(StopEventKind.opened));
      expect(detector.hasOpenStop, isTrue);
    });

    test('the stop starts when the vehicle stopped, not at the threshold', () {
      final detector = StopDetector(tripId: 7);

      final opened = stationary(detector, fromSecond: 0, toSecond: 130)
          .firstWhere((e) => e.kind == StopEventKind.opened);

      expect(opened.stop.startTime, t0);
      expect(opened.stop.tripId, 7);
    });

    test('a configured threshold is honoured', () {
      final quick = StopDetector(
        tripId: 1,
        minimumStopDuration: const Duration(seconds: 30),
      );
      final slow = StopDetector(
        tripId: 1,
        minimumStopDuration: const Duration(minutes: 10),
      );

      final sameFeed = [for (var s = 0; s <= 120; s += 10) fix(second: s)];

      final quickEvents = sameFeed.map(quick.observe).nonNulls.toList();
      final slowEvents = sameFeed.map(slow.observe).nonNulls.toList();

      expect(
        quickEvents.map((e) => e.kind),
        contains(StopEventKind.opened),
      );
      expect(slowEvents, isEmpty);
    });
  });

  group('closing a stop', () {
    test('movement closes it and fixes the end time', () {
      final detector = StopDetector(tripId: 1);

      stationary(detector, fromSecond: 0, toSecond: 200);
      final closed = detector.observe(
        fix(second: 210, speed: 12, metresNorth: 60),
      );

      expect(closed, isNotNull);
      expect(closed!.kind, StopEventKind.closed);
      expect(closed.stop.startTime, t0);
      expect(closed.stop.endTime, t0.add(const Duration(seconds: 210)));
      expect(closed.stop.duration, const Duration(seconds: 210));
      expect(detector.hasOpenStop, isFalse);
    });

    test('finishing the trip closes an open stop', () {
      final detector = StopDetector(tripId: 1);
      stationary(detector, fromSecond: 0, toSecond: 200);

      final closed = detector.finish(t0.add(const Duration(seconds: 240)));

      expect(closed, isNotNull);
      expect(closed!.kind, StopEventKind.closed);
      expect(closed.stop.duration, const Duration(seconds: 240));
    });

    test('finishing with only a candidate produces nothing', () {
      final detector = StopDetector(tripId: 1);
      stationary(detector, fromSecond: 0, toSecond: 60);

      expect(detector.finish(t0.add(const Duration(seconds: 70))), isNull);
    });

    test('an open stop keeps being updated while it lasts', () {
      final detector = StopDetector(tripId: 1);
      final events = stationary(detector, fromSecond: 0, toSecond: 300);

      final updates = events.where((e) => e.kind == StopEventKind.updated);
      expect(updates, isNotEmpty);
      expect(updates.last.stop.sampleCount, greaterThan(1));
    });
  });

  group('movement cancels a candidate', () {
    test('creeping forward in traffic does not accumulate one long stop', () {
      final detector = StopDetector(tripId: 1);

      // Stand, creep, stand, creep — each wait well under the threshold.
      for (var cycle = 0; cycle < 4; cycle++) {
        final base = cycle * 60;
        stationary(detector, fromSecond: base, toSecond: base + 40);
        detector.observe(
          fix(second: base + 50, speed: 8, metresNorth: 30.0 * (cycle + 1)),
        );
      }

      expect(detector.hasOpenStop, isFalse);
      expect(detector.hasCandidate, isFalse);
    });

    test('drifting well beyond the accuracy radius cancels it', () {
      final detector = StopDetector(tripId: 1);

      stationary(detector, fromSecond: 0, toSecond: 60);
      // Speed still reads zero, but the position has walked 80 m: that is not
      // a parked car, whatever the speed says.
      detector.observe(fix(second: 70, metresNorth: 80));

      expect(detector.hasCandidate, isFalse);
    });

    test('drift inside the accuracy radius does not', () {
      final detector = StopDetector(tripId: 1);

      stationary(detector, fromSecond: 0, toSecond: 120, accuracy: 20);
      // 12 m of wander on 20 m fixes is noise, not movement.
      final event = detector.observe(fix(second: 130, metresNorth: 12, accuracy: 20));

      expect(detector.hasOpenStop, isTrue);
      expect(event?.kind, anyOf(StopEventKind.opened, StopEventKind.updated));
    });
  });

  group('poor GPS does not invent stops', () {
    test('unusable fixes neither open a stop', () {
      final detector = StopDetector(tripId: 1);

      for (var s = 0; s <= 300; s += 10) {
        detector.observe(fix(second: s, accuracy: 400));
      }

      expect(detector.hasOpenStop, isFalse);
      expect(detector.hasCandidate, isFalse);
    });

    test('nor end one', () {
      final detector = StopDetector(tripId: 1);
      stationary(detector, fromSecond: 0, toSecond: 200);

      // A tunnel: garbage fixes for a while. The stop must survive them.
      for (var s = 210; s <= 260; s += 10) {
        expect(detector.observe(fix(second: s, accuracy: 900)), isNull);
      }

      expect(detector.hasOpenStop, isTrue);
    });

    test('a fix with no speed reading cannot start a stop', () {
      final detector = StopDetector(tripId: 1);

      // Core Location reports a negative speed when it does not know.
      for (var s = 0; s <= 300; s += 10) {
        detector.observe(fix(second: s, speed: -1));
      }

      expect(detector.hasCandidate, isFalse);
      expect(detector.hasOpenStop, isFalse);
    });

    test('invalid coordinates are ignored outright', () {
      final detector = StopDetector(tripId: 1);

      final broken = LocationPoint(
        latitude: double.nan,
        longitude: 0,
        altitude: 0,
        speed: 0,
        bearing: 0,
        accuracy: -1,
        timestamp: t0,
      );

      expect(detector.observe(broken), isNull);
      expect(detector.hasCandidate, isFalse);
    });
  });

  group('multiple stops', () {
    test('a drive with two real stops reports both', () {
      final detector = StopDetector(tripId: 3);
      final stops = <StopEvent>[];

      void drive(int from, int to, double metres) {
        for (var s = from; s <= to; s += 10) {
          final event = detector.observe(
            fix(second: s, speed: 14, metresNorth: metres),
          );
          if (event != null) stops.add(event);
        }
      }

      stops.addAll(stationary(detector, fromSecond: 0, toSecond: 300));
      drive(310, 600, 500);
      stops.addAll(
        stationary(
          detector,
          fromSecond: 610,
          toSecond: 1000,
          metresNorth: 2000,
        ),
      );
      drive(1010, 1200, 3000);

      final closed = stops.where((e) => e.kind == StopEventKind.closed);
      expect(closed, hasLength(2));
      expect(closed.first.stop.duration, const Duration(seconds: 310));
      expect(closed.last.stop.duration, const Duration(seconds: 400));
    });
  });

  group('the recorded stop itself', () {
    test('takes its position from the most accurate fix seen', () {
      final detector = StopDetector(tripId: 1);

      detector.observe(fix(second: 0, accuracy: 25, metresNorth: 0));
      detector.observe(fix(second: 30, accuracy: 4, metresNorth: 3));
      detector.observe(fix(second: 60, accuracy: 18, metresNorth: 1));
      final opened = detector
          .observe(fix(second: 130, accuracy: 12, metresNorth: 2))!;

      expect(opened.stop.horizontalAccuracy, 4);
      expect(
        opened.stop.latitude * metresPerDegree,
        closeTo(3, 0.001),
      );
    });

    test('reports the average accuracy and the sample count', () {
      final detector = StopDetector(tripId: 1);

      detector.observe(fix(second: 0, accuracy: 10));
      detector.observe(fix(second: 60, accuracy: 20));
      final opened = detector.observe(fix(second: 130, accuracy: 30))!;

      expect(opened.stop.sampleCount, 3);
      expect(opened.stop.averageAccuracy, closeTo(20, 0.001));
    });

    test('an out-of-order fix is ignored', () {
      final detector = StopDetector(tripId: 1);

      detector.observe(fix(second: 100));
      expect(detector.observe(fix(second: 50)), isNull);
      expect(detector.hasCandidate, isTrue);
    });
  });

  group('quality gate agrees with the shared rating', () {
    test('the detector trusts exactly the dependable grades', () {
      for (final accuracy in [3.0, 8.0, 20.0]) {
        expect(
          LocationQualityRating.qualityOf(accuracy).isDependable,
          isTrue,
          reason: '$accuracy m should be usable for stop detection',
        );
      }
      for (final accuracy in [50.0, 200.0, -1.0]) {
        expect(
          LocationQualityRating.qualityOf(accuracy).isDependable,
          isFalse,
          reason: '$accuracy m should not decide a stop',
        );
      }
    });
  });
}
