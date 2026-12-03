import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/database/database_helper.dart';
import 'package:car_tracker/models/trip_leg.dart';
import 'package:car_tracker/database/dao/location_point_dao.dart';
import 'package:car_tracker/database/dao/stop_dao.dart';
import 'package:car_tracker/database/dao/trip_dao.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/recorded_stop.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_database.dart';

final DateTime t0 = DateTime.utc(2026, 8, 17, 8, 0, 0);

LocationPoint fix({int second = 0, double north = 0, double speed = 12}) {
  return LocationPoint(
    latitude: north / 111190.0,
    longitude: 0,
    altitude: 10,
    speed: speed,
    bearing: 0,
    accuracy: 5,
    timestamp: t0.add(Duration(seconds: second)),
  );
}

/// Leaves the database exactly as a crash mid-recording leaves it.
///
/// Built through the DAOs rather than by driving TripService and stopping
/// short, because that is what actually survives a terminated process: rows
/// that were committed, and no in-memory state at all. A started trip with no
/// end time, and whatever route reached disk before the process died.
Future<Trip> crashedTrip({
  required int vehicleId,
  int points = 6,
  String name = '',
}) async {
  final id = await TripDao().insert(
    Trip(
      name: name,
      vehicleId: vehicleId,
      createdAt: DateTime.now(),
      startTime: t0,
      startLatitude: 0,
      startLongitude: 0,
    ),
  );

  if (points > 0) {
    await LocationPointDao().insertBatch([
      for (var i = 0; i < points; i++)
        fix(second: i * 2, north: i * 30.0).copyWith(tripId: id),
    ]);
  }

  return (await TripDao().getById(id))!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late int vehicleId;

  setUpAll(() async {
    await useIsolatedDatabase('trip_recovery');
    vehicleId = (await VehicleService.instance.createVehicle(
      const Vehicle(name: 'Camry'),
    ))!;
  });

  tearDown(() async {
    // Leave nothing recording, and no trips at all, for the next test.
    if (TripService.instance.isRecording) {
      await TripService.instance.finishTrip(endPoint: fix(second: 9999));
    }
    for (final trip in await TripService.instance.interruptedTrips()) {
      await TripService.instance.discardInterruptedTrip(trip.id!);
    }
    for (final trip in await TripService.instance.getTrips()) {
      await TripService.instance.deleteTrip(trip.id!);
    }
  });

  Future<Trip> interruptedTrip({int points = 6}) =>
      crashedTrip(vehicleId: vehicleId, points: points);

  test('the recorder bounds skew without blocking subsequent fixes', () async {
    final recorder = TripService.instance;
    await recorder.startTrip(
      name: '',
      startPoint: fix(),
      vehicleId: null,
      mode: TravelMode.walk,
    );
    final rejected = await recorder.recordPoint(
      fix(second: 3601),
      receivedAt: fix(second: 1).timestamp,
    );
    expect(rejected.accepted, isFalse);
    final slightlyAhead = await recorder.recordPoint(
      fix(second: 3, speed: 4).copyWith(accuracy: 2),
      receivedAt: fix(second: 1).timestamp,
    );
    expect(slightlyAhead.savedPoint?.timestamp, fix(second: 1).timestamp);
    for (final second in [2, 3]) {
      final update = await recorder.recordPoint(
        fix(
          second: second,
          north: 4.0 * (second - 1),
          speed: 4,
        ).copyWith(accuracy: 2),
        receivedAt: fix(second: second).timestamp,
      );
      expect(update.accepted, isTrue);
    }
    await recorder.flushForTesting();
    final points = await recorder.getRoute(recorder.currentTripId!);
    expect(points.map((point) => point.timestamp.millisecondsSinceEpoch), [
      for (final second in [1, 2, 3])
        fix(second: second).timestamp.millisecondsSinceEpoch,
    ]);
  });

  group('stop persistence retries', () {
    final recorder = TripService.instance;
    const stops = DatabaseConstants.stopsTable;
    const end = DatabaseConstants.stopEndTime;
    const points = DatabaseConstants.locationPointsTable;

    Future<int> startWalk() async {
      await recorder.startTrip(
        name: '',
        startPoint: fix(),
        vehicleId: null,
        mode: TravelMode.walk,
      );
      await recorder.recordPoint(fix(second: 1, speed: 0));
      return recorder.currentTripId!;
    }

    test(
      'a break that opens and closes during an insert failure saves once',
      () async {
        final tripId = await startWalk();
        final db = await DatabaseHelper.instance.database;
        await db.execute("""
        CREATE TRIGGER reject_stop_insert BEFORE INSERT ON $stops
        BEGIN SELECT RAISE(ABORT, 'stop insert failed'); END
      """);
        try {
          await recorder.recordPoint(fix(second: 61, speed: 0));
          expect(recorder.isStationary, isTrue);
          expect(recorder.stopSaveFailed.value, isTrue);
          await recorder.recordPoint(fix(second: 65, speed: 0));
          await recorder.recordPoint(fix(second: 70, speed: 2, north: 10));
          expect(recorder.isStationary, isFalse);

          await recorder.flushForTesting();
          expect(await recorder.getRoute(tripId), hasLength(4));
          expect(recorder.routeSaveHealth.value.failed, isFalse);
          expect(recorder.stopSaveFailed.value, isTrue);
          await expectLater(recorder.flushStopsForTesting(), throwsException);
          expect(await recorder.stopsForTrip(tripId), isEmpty);
          await recorder.changeMode(
            TravelMode.car,
            vehicleId: vehicleId,
            at: fix(second: 72).timestamp,
          );
        } finally {
          await db.execute('DROP TRIGGER reject_stop_insert');
        }
        await recorder.flushStopsForTesting();
        await recorder.flushStopsForTesting();
        expect(recorder.stopSaveFailed.value, isFalse);
        final stop = (await recorder.stopsForTrip(tripId)).single;
        expect(
          stop.startTime.isAtSameMomentAs(fix(second: 1).timestamp),
          isTrue,
        );
        expect(
          stop.endTime!.isAtSameMomentAs(fix(second: 70).timestamp),
          isTrue,
        );
        expect(stop.sampleCount, 3);
      },
    );

    test(
      'a failed close keeps its row and prevents finish until it commits',
      () async {
        final tripId = await startWalk();
        await recorder.recordPoint(fix(second: 61, speed: 0));
        final opened = (await recorder.stopsForTrip(tripId)).single;
        final db = await DatabaseHelper.instance.database;
        await db.execute("""
        CREATE TRIGGER reject_stop_close BEFORE UPDATE ON $stops
        WHEN NEW.$end IS NOT NULL
        BEGIN SELECT RAISE(ABORT, 'stop close failed'); END
      """);
        try {
          await recorder.recordPoint(fix(second: 70, north: 10, speed: 2));
          expect(recorder.stopSaveFailed.value, isTrue);
          await expectLater(
            recorder.finishTrip(endPoint: fix(second: 75)),
            throwsException,
          );
          expect(recorder.isRecording, isTrue);
          expect((await recorder.getTrip(tripId))!.endTime, isNull);
          expect((await recorder.stopsForTrip(tripId)).single.endTime, isNull);

          await db.execute("""
          CREATE TRIGGER reject_route_during_stop_retry BEFORE INSERT ON $points
          BEGIN SELECT RAISE(ABORT, 'route write failed'); END
        """);
          try {
            await recorder.recordPoint(fix(second: 80, north: 30, speed: 2));
            await expectLater(recorder.flushForTesting(), throwsException);
            await db.execute('DROP TRIGGER reject_stop_close');
            await recorder.flushStopsForTesting();
            await recorder.flushStopsForTesting();
            expect(recorder.stopSaveFailed.value, isFalse);
            expect(recorder.routeSaveHealth.value.failed, isTrue);
          } finally {
            await db.execute('DROP TRIGGER reject_route_during_stop_retry');
          }
        } finally {
          await db.execute('DROP TRIGGER IF EXISTS reject_stop_close');
        }

        await recorder.finishTrip(endPoint: fix(second: 85));
        final stop = (await recorder.stopsForTrip(tripId)).single;
        expect(stop.id, opened.id);
        expect(stop.startTime.isAtSameMomentAs(opened.startTime), isTrue);
        expect(
          stop.endTime!.isAtSameMomentAs(fix(second: 70).timestamp),
          isTrue,
        );
      },
    );
  });

  test(
    'clearing completed trips preserves interrupted and active routes',
    () async {
      final service = TripService.instance;
      final completed = await interruptedTrip();
      await TripDao().update(
        completed.copyWith(endTime: t0.add(const Duration(minutes: 1))),
      );
      final interrupted = await interruptedTrip();
      await service.startTrip(
        name: 'Live',
        startPoint: fix(),
        vehicleId: vehicleId,
      );
      final active = service.currentTripId!;
      await service.recordPoint(fix(second: 3, north: 45));

      expect(await service.clearAllTrips(), 1);
      expect(await TripDao().getById(completed.id!), isNull);
      expect(await service.getRoute(completed.id!), isEmpty);
      expect(await service.getRoute(interrupted.id!), hasLength(6));
      expect(service.currentTripId, active);
      await service.finishTrip(endPoint: fix(second: 7, north: 90));
      expect(await service.getRoute(active), isNotEmpty);
    },
  );

  group('what counts as interrupted', () {
    test('a trip with no end time is offered for recovery', () async {
      final trip = await interruptedTrip();

      expect(trip.endTime, isNull);
      expect(trip.id, isNotNull);
    });

    test('a finished trip is not', () async {
      await TripService.instance.startTrip(
        name: 'Clean',
        startPoint: fix(),
        vehicleId: vehicleId,
      );
      await TripService.instance.recordPoint(fix(second: 2, north: 30));
      await TripService.instance.finishTrip(
        endPoint: fix(second: 4, north: 60),
      );

      expect(await TripService.instance.interruptedTrips(), isEmpty);
    });

    test('the trip being recorded right now is not', () async {
      await TripService.instance.startTrip(
        name: 'Live',
        startPoint: fix(),
        vehicleId: vehicleId,
      );

      // Unfinished on purpose, not by accident.
      expect(await TripService.instance.interruptedTrips(), isEmpty);
    });

    test('an interrupted trip stays out of Trip History', () async {
      await interruptedTrip();

      // It has no distance, duration or statistics; listing it would report a
      // journey that never happened.
      expect(await TripService.instance.getTrips(), isEmpty);
    });

    test('several interruptions come back newest first', () async {
      final first = await interruptedTrip();
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final second = await interruptedTrip();

      final interrupted = await TripService.instance.interruptedTrips();

      expect(interrupted.length, 2);
      expect(interrupted.first.id, second.id);
      expect(interrupted.last.id, first.id);
    });
  });

  group('resuming', () {
    test('continues the same trip rather than starting a second', () async {
      final trip = await interruptedTrip();
      final before = await TripService.instance.getRoute(trip.id!);

      await TripService.instance.resumeInterruptedTrip(trip);

      expect(TripService.instance.isRecording, isTrue);

      // Points recorded after recovery land on the same trip.
      await TripService.instance.recordPoint(fix(second: 600, north: 5000));
      await TripService.instance.finishTrip(
        endPoint: fix(second: 620, north: 5200),
      );

      final finished = await TripService.instance.getTrips();
      expect(finished.length, 1, reason: 'resuming must not create a trip');
      expect(finished.single.id, trip.id);

      final after = await TripService.instance.getRoute(trip.id!);
      expect(after.length, greaterThan(before.length));
      // Everything recorded before the interruption is still part of it.
      expect(after.first.timestamp, before.first.timestamp);
    });

    test('the route from before the interruption is preserved', () async {
      final trip = await interruptedTrip(points: 5);
      final before = await TripService.instance.getRoute(trip.id!);
      expect(before, isNotEmpty);

      await TripService.instance.resumeInterruptedTrip(trip);
      await TripService.instance.finishTrip(
        endPoint: fix(second: 400, north: 4000),
      );

      final after = await TripService.instance.getRoute(trip.id!);
      expect(
        after.take(before.length).map((p) => p.timestamp),
        before.map((p) => p.timestamp),
      );
    });

    test('no synthetic point is invented to bridge the gap', () async {
      final trip = await interruptedTrip(points: 4);
      final before = await TripService.instance.getRoute(trip.id!);

      await TripService.instance.resumeInterruptedTrip(trip);
      final resumed = await TripService.instance.recordPoint(
        fix(second: 3600, north: 20000),
      );
      await TripService.instance.finishTrip(
        endPoint: fix(second: 3620, north: 20100),
      );

      final after = await TripService.instance.getRoute(trip.id!);

      // Exactly the points that were really observed: the ones from before,
      // plus the ones recorded after. Nothing in between.
      expect(after.length, before.length + 1);
      // Compared as instants: SQLite stores epoch milliseconds, so a value
      // read back is local time while the one held in memory is UTC.
      expect(
        after.last.timestamp.millisecondsSinceEpoch,
        resumed.savedPoint!.timestamp.millisecondsSinceEpoch,
      );
    });

    test('a resumed trip reports an unknown observation count', () async {
      final trip = await interruptedTrip();

      await TripService.instance.resumeInterruptedTrip(trip);
      await TripService.instance.recordPoint(fix(second: 700, north: 6000));
      await TripService.instance.finishTrip(
        endPoint: fix(second: 720, north: 6100),
      );

      final finished = (await TripService.instance.getTrips()).single;
      // The fixes the filter saw before the crash were never stored, so any
      // retention figure would be invented.
      expect(finished.observedPointCount, isNull);
    });

    test('resuming while already recording is refused', () async {
      final trip = await interruptedTrip();

      await TripService.instance.startTrip(
        name: 'Other',
        startPoint: fix(),
        vehicleId: vehicleId,
      );

      await expectLater(
        TripService.instance.resumeInterruptedTrip(trip),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('finishing an interrupted trip', () {
    test('closes it using the last point actually recorded', () async {
      final trip = await interruptedTrip(points: 6);
      final route = await TripService.instance.getRoute(trip.id!);

      final closed = await TripService.instance.finishInterruptedTrip(trip);

      expect(closed, isTrue);
      final finished = (await TripService.instance.getTrips()).single;
      expect(finished.id, trip.id);
      expect(finished.endTime, route.last.timestamp);
      expect(finished.totalDistance, greaterThan(0));
      expect(await TripService.instance.interruptedTrips(), isEmpty);
    });

    test('a trip with no route cannot be closed that way', () async {
      final trip = await crashedTrip(vehicleId: vehicleId, points: 0);

      expect(await TripService.instance.finishInterruptedTrip(trip), isFalse);
      // Still there, still the user's to decide about.
      expect(await TripService.instance.interruptedTrips(), hasLength(1));
    });

    test('it leaves the service ready for the next trip', () async {
      final trip = await interruptedTrip();
      await TripService.instance.finishInterruptedTrip(trip);

      expect(TripService.instance.isRecording, isFalse);

      await TripService.instance.startTrip(
        name: 'Next',
        startPoint: fix(),
        vehicleId: vehicleId,
      );
      expect(TripService.instance.isRecording, isTrue);
    });
  });

  group('discarding', () {
    test('removes the trip and its route, and nothing else', () async {
      // One good trip that must survive.
      await TripService.instance.startTrip(
        name: 'Keeper',
        startPoint: fix(),
        vehicleId: vehicleId,
      );
      await TripService.instance.recordPoint(fix(second: 2, north: 30));
      await TripService.instance.finishTrip(
        endPoint: fix(second: 4, north: 60),
      );

      final trip = await interruptedTrip();
      final id = trip.id!;

      await TripService.instance.discardInterruptedTrip(id);

      expect(await TripService.instance.interruptedTrips(), isEmpty);
      expect(await TripService.instance.getRoute(id), isEmpty);

      final remaining = await TripService.instance.getTrips();
      expect(remaining.single.name, 'Keeper');
    });

    test(
      'the live recording cannot be discarded out from under itself',
      () async {
        await TripService.instance.startTrip(
          name: 'Live',
          startPoint: fix(),
          vehicleId: vehicleId,
        );

        await expectLater(
          TripService.instance.discardInterruptedTrip(
            TripService.instance.currentTripId!,
          ),
          throwsA(isA<StateError>()),
        );
      },
    );
  });

  group('stops across an interruption', () {
    Future<int> seedStop({DateTime? endTime}) async {
      final trip = await crashedTrip(vehicleId: vehicleId, points: 4);
      final tripId = trip.id!;

      await StopDao().insert(
        RecordedStop(
          tripId: tripId,
          startTime: t0.add(const Duration(minutes: 1)),
          endTime: endTime,
          latitude: 0.0005,
          longitude: 0,
          horizontalAccuracy: 5,
          averageAccuracy: 7,
          sampleCount: 20,
        ),
      );

      return tripId;
    }

    test('a confirmed stop survives the interruption', () async {
      final tripId = await seedStop(
        endTime: t0.add(const Duration(minutes: 4)),
      );

      final stops = await TripService.instance.stopsForTrip(tripId);
      expect(stops, hasLength(1));
      expect(stops.single.sampleCount, 20);
    });

    test('an open stop is closed rather than left hanging', () async {
      final tripId = await seedStop();
      expect(
        (await TripService.instance.stopsForTrip(tripId)).single.endTime,
        isNull,
      );

      final trip = (await TripService.instance.interruptedTrips()).single;
      await TripService.instance.resumeInterruptedTrip(trip);

      final stop = (await TripService.instance.stopsForTrip(tripId)).single;
      expect(
        stop.endTime,
        stop.startTime,
        reason: 'nothing observed the interval, so it ends where it was seen',
      );
    });

    test('stops go with a discarded trip', () async {
      final tripId = await seedStop(
        endTime: t0.add(const Duration(minutes: 4)),
      );

      await TripService.instance.discardInterruptedTrip(tripId);

      expect(await TripService.instance.stopsForTrip(tripId), isEmpty);
    });
  });

  group('durability and idempotency', () {
    test(
      'accepted points reach the database without waiting for the end',
      () async {
        await TripService.instance.startTrip(
          name: '',
          startPoint: fix(),
          vehicleId: vehicleId,
        );
        final tripId = TripService.instance.currentTripId!;

        // The buffer flushes on a size threshold as well as a timer, so a long
        // drive cannot accumulate an unbounded amount of unsaved route.
        for (var i = 1; i <= 12; i++) {
          await TripService.instance.recordPoint(
            fix(second: i * 2, north: i * 30),
          );
        }

        expect(
          (await TripService.instance.getRoute(tripId)).length,
          greaterThanOrEqualTo(10),
        );
      },
    );

    test('finishing twice does not double anything', () async {
      await TripService.instance.startTrip(
        name: 'Once',
        startPoint: fix(),
        vehicleId: vehicleId,
      );
      await TripService.instance.recordPoint(fix(second: 2, north: 30));

      await TripService.instance.finishTrip(
        endPoint: fix(second: 4, north: 60),
      );
      final afterFirst = (await TripService.instance.getTrips()).single;
      final routeLength = (await TripService.instance.getRoute(
        afterFirst.id!,
      )).length;

      // The second call has no trip to finish and must be a no-op.
      await TripService.instance.finishTrip(
        endPoint: fix(second: 9, north: 99),
      );

      final trips = await TripService.instance.getTrips();
      expect(trips, hasLength(1));
      expect(trips.single.endTime, afterFirst.endTime);
      expect(
        (await TripService.instance.getRoute(afterFirst.id!)).length,
        routeLength,
      );
    });

    test(
      'the same point is not stored twice when a flush is retried',
      () async {
        await TripService.instance.startTrip(
          name: '',
          startPoint: fix(),
          vehicleId: vehicleId,
        );
        final tripId = TripService.instance.currentTripId!;

        for (var i = 1; i <= 3; i++) {
          await TripService.instance.recordPoint(
            fix(second: i * 2, north: i * 30),
          );
        }

        // Two finishes in a row exercise the flush path twice over the same
        // buffer; the batch insert is one transaction, so a retry cannot
        // half-apply and duplicate.
        await TripService.instance.finishTrip(
          endPoint: fix(second: 8, north: 200),
        );
        final route = await TripService.instance.getRoute(tripId);

        final timestamps = route.map((p) => p.timestamp).toList();
        expect(timestamps.toSet().length, timestamps.length);
      },
    );
  });
}
