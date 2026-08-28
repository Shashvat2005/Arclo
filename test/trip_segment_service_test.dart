import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/database/dao/location_point_dao.dart';
import 'package:car_tracker/database/dao/trip_dao.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/trip_segment.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/services/trip/stop_detector.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_database.dart';

final DateTime t0 = DateTime.utc(2026, 8, 20, 8, 0, 0);

const double metresPerDegree = 111190.0;

LocationPoint fix({
  double second = 0,
  double north = 0,
  double speed = 1.0,
  double accuracy = 3,
}) {
  return LocationPoint(
    latitude: north / metresPerDegree,
    longitude: 0,
    altitude: 10,
    speed: speed,
    bearing: 0,
    accuracy: accuracy,
    timestamp: t0.add(Duration(milliseconds: (second * 1000).round())),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late int vehicleId;
  final service = TripService.instance;

  setUpAll(() async {
    await useIsolatedDatabase('trip_segment_service');
    vehicleId = (await VehicleService.instance.createVehicle(
      const Vehicle(name: 'Camry'),
    ))!;
  });

  tearDown(() async {
    if (service.isRecording) await service.discardCurrentTrip();
    for (final trip in await service.interruptedTrips()) {
      await service.discardInterruptedTrip(trip.id!);
    }
    for (final trip in await service.getTrips()) {
      await service.deleteTrip(trip.id!);
    }
  });

  Future<int> start([TravelMode mode = TravelMode.walking]) async {
    await service.startTrip(
      name: 'Journey',
      startPoint: fix(),
      vehicleId: vehicleId,
      travelMode: mode,
    );
    return service.currentTripId!;
  }

  Future<List<TripSegment>> segments(int tripId) =>
      service.segmentsForTrip(tripId);

  // ------------------------------------------------------------ starting up

  group('a journey starts with one segment', () {
    test('exactly one trip and exactly one segment', () async {
      final tripId = await start(TravelMode.walking);

      expect((await service.interruptedTrips()).length, 0);
      final rows = await segments(tripId);
      expect(rows, hasLength(1));
      expect(rows.single.travelMode, TravelMode.walking);
      expect(rows.single.isOpen, isTrue);
    });

    test('it opens where the trip opens, from the GPS clock', () async {
      final tripId = await start();
      final trip = await TripDao().getById(tripId);

      // Not DateTime.now(): the trip's own start comes from the fix, and two
      // different clocks for the same instant is how a segment ends up
      // starting before the journey it belongs to.
      expect(
        (await segments(tripId)).single.startTime.isAtSameMomentAs(
          trip!.startTime!,
        ),
        isTrue,
      );
    });

    test('the trip row keeps the mode it opened with', () async {
      final tripId = await start(TravelMode.train);
      expect((await TripDao().getById(tripId))!.travelMode, TravelMode.train);
    });

    test('and the service reports it as active', () async {
      await start(TravelMode.cycling);
      expect(service.activeTravelMode, TravelMode.cycling);
      expect(service.activeSegment?.travelMode, TravelMode.cycling);
    });
  });

  // --------------------------------------------------------- changing modes

  group('changing mode mid-journey', () {
    test('closes the old segment and opens a new one', () async {
      final tripId = await start(TravelMode.walking);
      await service.changeTravelMode(TravelMode.train);

      final rows = await segments(tripId);
      expect(rows, hasLength(2));
      expect(rows[0].travelMode, TravelMode.walking);
      expect(rows[0].isOpen, isFalse);
      expect(rows[1].travelMode, TravelMode.train);
      expect(rows[1].isOpen, isTrue);
    });

    test('it is still the same trip', () async {
      final tripId = await start(TravelMode.walking);
      await service.changeTravelMode(TravelMode.train);
      await service.changeTravelMode(TravelMode.car);

      // The whole point: a walk, a metro ride and a drive are one journey.
      expect(service.currentTripId, tripId);
      expect(service.isRecording, isTrue);
      final trips = await TripDao().getAll();
      expect(trips.where((t) => t.id == tripId), hasLength(1));
      expect(trips, hasLength(1));
    });

    test('several changes are all recorded, in order', () async {
      final tripId = await start(TravelMode.walking);
      await service.changeTravelMode(TravelMode.train);
      await service.changeTravelMode(TravelMode.car);
      await service.changeTravelMode(TravelMode.walking);

      final rows = await segments(tripId);
      expect(rows.map((s) => s.travelMode), [
        TravelMode.walking,
        TravelMode.train,
        TravelMode.car,
        TravelMode.walking,
      ]);

      for (var i = 1; i < rows.length; i++) {
        expect(
          rows[i].startTime.isBefore(rows[i - 1].startTime),
          isFalse,
          reason: 'segments must run forwards',
        );
      }
    });

    test('with no gap and no overlap at the boundary', () async {
      final tripId = await start(TravelMode.walking);
      await service.changeTravelMode(TravelMode.train);
      await service.changeTravelMode(TravelMode.car);

      final rows = await segments(tripId);
      for (var i = 1; i < rows.length; i++) {
        // One instant serves as both the old end and the new start, so the
        // journey is continuous and no moment belongs to two modes.
        expect(rows[i - 1].endTime, rows[i].startTime);
      }
    });

    test('never leaves two segments open', () async {
      final tripId = await start(TravelMode.walking);
      await service.changeTravelMode(TravelMode.train);
      await service.changeTravelMode(TravelMode.car);

      expect((await segments(tripId)).where((s) => s.isOpen), hasLength(1));
    });

    test('choosing the mode already active does nothing at all', () async {
      final tripId = await start(TravelMode.train);
      final before = await segments(tripId);

      expect(await service.changeTravelMode(TravelMode.train), isFalse);

      // Not an error, and not a duplicate row: a second tap on the mode
      // already selected is something users do.
      expect(await segments(tripId), hasLength(before.length));
    });

    test('and outside a recording it is refused rather than throwing',
        () async {
      expect(await service.changeTravelMode(TravelMode.car), isFalse);
      expect(service.isRecording, isFalse);
    });

    test('it neither finishes the trip nor starts another', () async {
      final tripId = await start(TravelMode.walking);
      await service.changeTravelMode(TravelMode.car);

      final trip = await TripDao().getById(tripId);
      expect(trip!.endTime, isNull, reason: 'the journey is still running');
      expect(await TripDao().getAll(), hasLength(1));
    });
  });

  // ----------------------------------------------- what the change does not do

  group('a mode change disturbs nothing it should not', () {
    test('the route recorded so far is untouched', () async {
      final tripId = await start(TravelMode.walking);

      await service.recordPoint(fix(second: 1, north: 4, speed: 1.5));
      await service.recordPoint(fix(second: 2, north: 8, speed: 1.5));
      await service.changeTravelMode(TravelMode.train);
      await service.recordPoint(fix(second: 3, north: 60, speed: 25));

      // Points are batched, so the route only reaches disk on a flush. The
      // trip is finished to force one; nothing about the assertions below
      // depends on that.
      await service.finishTrip(endPoint: fix(second: 4, north: 90));

      final route = await service.getRoute(tripId);

      // No point discarded, none re-examined, and nothing synthetic inserted
      // to bridge the change.
      expect(route.length, greaterThanOrEqualTo(3));
      expect(
        route.first.timestamp.isAtSameMomentAs(
          t0.add(const Duration(seconds: 1)),
        ),
        isTrue,
        reason: 'the first recorded fix, unchanged by the mode change',
      );
      final gaps = <Duration>[
        for (var i = 1; i < route.length; i++)
          route[i].timestamp.difference(route[i - 1].timestamp),
      ];
      expect(gaps.every((g) => g > Duration.zero), isTrue);
    });

    test('the boundary lands on the route\'s own clock', () async {
      final tripId = await start(TravelMode.walking);
      await service.recordPoint(fix(second: 1, north: 4, speed: 1.5));
      await service.recordPoint(fix(second: 2, north: 8, speed: 1.5));

      await service.changeTravelMode(TravelMode.train);

      // Not DateTime.now(): a trip's start, end and route points all come from
      // the GPS clock, and a boundary on the device clock would sit a second
      // or two off the timeline it divides.
      //
      // Compared as instants. Times come back from SQLite in local time —
      // every model in this app reads them that way — so `==`, which also
      // compares the UTC flag, would fail on a value that is exactly right.
      final rows = await segments(tripId);
      final boundary = t0.add(const Duration(seconds: 2));
      expect(rows.first.endTime!.isAtSameMomentAs(boundary), isTrue);
      expect(rows.last.startTime.isAtSameMomentAs(boundary), isTrue);
    });

    test('the filter keeps its anchor rather than starting fresh', () async {
      await start(TravelMode.walking);
      await service.recordPoint(fix(second: 1, north: 8, speed: 1.2));

      await service.changeTravelMode(TravelMode.train);

      // Clearing it would make the next fix the "first point" of a route and
      // so accepted unconditionally — skipping every plausibility check at the
      // exact moment the user steps onto a platform.
      final jump = await service.recordPoint(
        fix(second: 2, north: 100000, speed: 0.5),
      );
      expect(jump.accepted, isFalse);
    });

    test('the new profile applies to the very next fix', () async {
      await start(TravelMode.car);
      await service.recordPoint(fix(second: 1, north: 10, speed: 5));

      // 90 m/s is impossible for a car and ordinary for a train.
      final asCar = await service.recordPoint(
        fix(second: 2, north: 100, speed: 90),
      );
      expect(asCar.accepted, isFalse);

      await service.changeTravelMode(TravelMode.train);

      final asTrain = await service.recordPoint(
        fix(second: 3, north: 190, speed: 90),
      );
      expect(asTrain.accepted, isTrue);
    });

    test('and the old profile no longer applies', () async {
      await start(TravelMode.walking);
      await service.recordPoint(fix(second: 1, north: 2, speed: 1));

      await service.changeTravelMode(TravelMode.car);

      // A 3 m step is a walk joining the route and a car's GPS drift.
      final step = await service.recordPoint(
        fix(second: 2, north: 5, speed: 1),
      );
      expect(step.accepted, isFalse);
    });
  });

  // -------------------------------------------------------- stop detection

  group('stop detection follows the mode without inventing anything', () {
    test('the thresholds change in place', () {
      final detector = StopDetector.forTravel(
        tripId: 1,
        profile: TravelMode.walking.profile,
        minimumStopDuration: const Duration(minutes: 3),
      );

      detector.reconfigure(TravelMode.train.profile);

      expect(detector.stationarySpeed, TravelMode.train.profile.stationarySpeed);
      expect(detector.movingSpeed, TravelMode.train.profile.movingSpeed);
      expect(
        detector.minimumDriftTolerance,
        TravelMode.train.profile.minimumDriftTolerance,
      );
    });

    test('the user\'s stop threshold is never overwritten', () {
      const chosen = Duration(minutes: 7);
      final detector = StopDetector.forTravel(
        tripId: 1,
        profile: TravelMode.walking.profile,
        minimumStopDuration: chosen,
      );

      for (final mode in TravelMode.values) {
        detector.reconfigure(mode.profile);
        expect(detector.minimumStopDuration, chosen);
      }
    });

    test('a candidate in progress survives the change', () {
      final detector = StopDetector.forTravel(
        tripId: 1,
        profile: TravelMode.walking.profile,
        minimumStopDuration: const Duration(minutes: 2),
      );

      // Standing still on a platform for 90 seconds before tapping Train.
      detector.observe(fix(second: 0, speed: 0.0));
      detector.observe(fix(second: 90, speed: 0.0));
      expect(detector.hasCandidate, isTrue);

      detector.reconfigure(TravelMode.train.profile);

      // The user really has been standing there since before they tapped.
      // Resetting would restart the clock and lose a stop they made.
      expect(detector.hasCandidate, isTrue);
      expect(detector.hasOpenStop, isFalse);

      final event = detector.observe(fix(second: 130, speed: 0.0));
      expect(event?.kind, StopEventKind.opened);
      expect(event!.stop.startTime.isAtSameMomentAs(t0), isTrue);
    });

    test('no stop is invented by the change itself', () {
      final detector = StopDetector.forTravel(
        tripId: 1,
        profile: TravelMode.car.profile,
        minimumStopDuration: const Duration(minutes: 2),
      );

      detector.observe(fix(second: 0, speed: 20));
      detector.reconfigure(TravelMode.train.profile);

      expect(detector.hasCandidate, isFalse);
      expect(detector.hasOpenStop, isFalse);
    });

    test('and an open stop is not cut short by it', () {
      final detector = StopDetector.forTravel(
        tripId: 1,
        profile: TravelMode.walking.profile,
        minimumStopDuration: const Duration(minutes: 1),
      );

      detector.observe(fix(second: 0, speed: 0.0));
      expect(detector.observe(fix(second: 70, speed: 0.0))?.kind,
          StopEventKind.opened);

      detector.reconfigure(TravelMode.train.profile);

      // Still open, and still this detector's to close: a replacement instance
      // would have left it running to the end of the trip.
      expect(detector.hasOpenStop, isTrue);
      final closed = detector.finish(t0.add(const Duration(seconds: 120)));
      expect(closed?.kind, StopEventKind.closed);
    });
  });

  group('the filter reconfigures without losing its place', () {
    test('the anchor survives', () {
      final filter = LocationFilter(
        settings: TravelMode.walking.profile.tune(const FilterSettings()),
      );

      filter.process(fix(second: 0, north: 0, speed: 1));
      final anchor = filter.lastAcceptedPoint;
      expect(anchor, isNotNull);

      filter.reconfigure(TravelMode.train.profile.tune(const FilterSettings()));

      expect(filter.lastAcceptedPoint, same(anchor));
      expect(filter.settings.maxSpeed, TravelMode.train.profile.maxSpeed);
    });
  });

  // ------------------------------------------------------------- finishing

  group('finishing', () {
    test('closes the final segment at the trip\'s end', () async {
      final tripId = await start(TravelMode.walking);
      await service.changeTravelMode(TravelMode.car);

      final end = fix(second: 600, north: 500);
      await service.finishTrip(endPoint: end);

      final rows = await segments(tripId);
      expect(rows.every((s) => !s.isOpen), isTrue);
      expect(rows.last.endTime!.isAtSameMomentAs(end.timestamp), isTrue);
    });

    test('and finishing again changes nothing', () async {
      final tripId = await start(TravelMode.walking);
      await service.recordPoint(fix(second: 1, north: 8, speed: 1.2));
      await service.finishTrip(endPoint: fix(second: 600, north: 500));

      final after = await segments(tripId);
      await service.finishTrip(endPoint: fix(second: 900, north: 900));

      expect(
        (await segments(tripId)).map((s) => s.endTime),
        after.map((s) => s.endTime),
      );
    });

    test('discarding takes every segment with it', () async {
      final tripId = await start(TravelMode.walking);
      await service.changeTravelMode(TravelMode.train);

      await service.discardCurrentTrip();

      expect(await segments(tripId), isEmpty);
    });
  });

  // -------------------------------------------------------------- recovery

  group('recovery', () {
    /// The database as a killed process leaves it: a committed trip row with
    /// no end time, and a segment still open.
    Future<Trip> crashedMidJourney(TravelMode mode) async {
      final tripId = await start(TravelMode.walking);
      if (mode != TravelMode.walking) await service.changeTravelMode(mode);

      await service.recordPoint(fix(second: 1, north: 30, speed: 8));
      await service.recordPoint(fix(second: 2, north: 60, speed: 8));

      // Forget everything in memory without touching the rows, which is what
      // a process being killed does.
      await service.abandonForTesting();

      return (await TripDao().getById(tripId))!;
    }

    for (final mode in TravelMode.values) {
      test('killed during ${mode.name} resumes as ${mode.name}', () async {
        final trip = await crashedMidJourney(mode);

        await service.resumeInterruptedTrip(trip);

        expect(service.activeTravelMode, mode);
        expect(service.activeSegment?.isOpen, isTrue);
      });
    }

    test('the open segment is continued, not replaced', () async {
      final trip = await crashedMidJourney(TravelMode.train);
      final before = await segments(trip.id!);
      final open = before.firstWhere((s) => s.isOpen);

      await service.resumeInterruptedTrip(trip);

      // A train ride interrupted by a crash is still one train ride. Opening a
      // fresh segment would split it at whatever moment the process died.
      expect(service.activeSegment?.id, open.id);
      expect(
        service.activeSegment!.startTime.isAtSameMomentAs(open.startTime),
        isTrue,
      );
      expect(await segments(trip.id!), hasLength(before.length));
    });

    test('and there is still exactly one open segment', () async {
      final trip = await crashedMidJourney(TravelMode.car);
      await service.resumeInterruptedTrip(trip);

      expect(
        (await segments(trip.id!)).where((s) => s.isOpen),
        hasLength(1),
      );
    });

    test('the mode can be changed again after resuming', () async {
      final trip = await crashedMidJourney(TravelMode.train);
      await service.resumeInterruptedTrip(trip);

      expect(await service.changeTravelMode(TravelMode.car), isTrue);
      expect(service.activeTravelMode, TravelMode.car);
      expect((await segments(trip.id!)).where((s) => s.isOpen), hasLength(1));
    });

    test('finishing an interrupted trip closes its open segment', () async {
      final trip = await crashedMidJourney(TravelMode.train);

      expect(await service.finishInterruptedTrip(trip), isTrue);

      final rows = await segments(trip.id!);
      expect(rows.every((s) => !s.isOpen), isTrue);

      // Closed at the last point actually recorded, never at "now": nothing
      // is invented to bridge the interruption.
      final route = await LocationPointDao().getByTripId(trip.id!);
      expect(
        rows.last.endTime!.isAtSameMomentAs(route.last.timestamp),
        isTrue,
      );
    });

    test('discarding an interrupted trip removes them', () async {
      final trip = await crashedMidJourney(TravelMode.walking);

      await service.discardInterruptedTrip(trip.id!);

      expect(await segments(trip.id!), isEmpty);
    });

    test('a legacy interrupted trip with no segments still resumes', () async {
      final tripId = await TripDao().insert(
        Trip(
          name: '',
          vehicleId: vehicleId,
          createdAt: DateTime.now(),
          startTime: t0,
          startLatitude: 0,
          startLongitude: 0,
          travelMode: TravelMode.cycling,
        ),
      );
      final trip = (await TripDao().getById(tripId))!;

      await service.resumeInterruptedTrip(trip);

      // One opens at the point recording resumes, under the mode the trip
      // started in — the earliest moment this build can honestly claim.
      expect(service.activeTravelMode, TravelMode.cycling);
      expect((await segments(tripId)).where((s) => s.isOpen), hasLength(1));
    });
  });
}
