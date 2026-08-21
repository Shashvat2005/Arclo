import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/database/dao/trip_dao.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/vehicle.dart';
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
    await useIsolatedDatabase('travel_mode_recording');
    vehicleId = (await VehicleService.instance.createVehicle(
      const Vehicle(name: 'Camry'),
    ))!;
  });

  tearDown(() async {
    if (service.isRecording) {
      await service.finishTrip(endPoint: fix(second: 999));
    }
  });

  Future<int> start(TravelMode mode) async {
    await service.startTrip(
      name: mode.name,
      startPoint: fix(),
      vehicleId: vehicleId,
      travelMode: mode,
    );
    return service.currentTripId!;
  }

  group('the mode is recorded with the trip', () {
    test('every mode reaches the database', () async {
      for (final mode in TravelMode.values) {
        final id = await start(mode);
        await service.finishTrip(endPoint: fix(second: 60, north: 100));

        final trip = await TripDao().getById(id);
        expect(trip!.travelMode, mode, reason: mode.name);
      }
    });

    test('a trip started without one is a drive', () async {
      // The default argument, which is what every existing call site gets.
      await service.startTrip(
        name: 'Unspecified',
        startPoint: fix(),
        vehicleId: vehicleId,
      );
      final id = service.currentTripId!;
      await service.finishTrip(endPoint: fix(second: 60, north: 100));

      expect((await TripDao().getById(id))!.travelMode, TravelMode.car);
    });
  });

  group('the mode configures the pipeline, not just the row', () {
    /// Whether a 4 m step four seconds later joins the route.
    Future<bool> acceptsWalkingStep(TravelMode mode) async {
      await start(mode);

      // The first fix through the filter is always accepted; the second is
      // the one being judged.
      await service.recordPoint(fix(second: 1, north: 0.2, speed: 1.0));
      final update = await service.recordPoint(
        fix(second: 5, north: 4.2, speed: 1.0),
      );

      await service.finishTrip(endPoint: fix(second: 60, north: 5));
      return update.savedPoint != null;
    }

    test('a walking step joins the route when recording a walk', () async {
      expect(await acceptsWalkingStep(TravelMode.walking), isTrue);
    });

    test('the same step is drift when recording a drive', () async {
      expect(await acceptsWalkingStep(TravelMode.car), isFalse);
    });

    test('rail speed survives when recording a train', () async {
      await start(TravelMode.train);

      await service.recordPoint(fix(second: 1, speed: 80));
      final update = await service.recordPoint(
        fix(second: 6, north: 400, speed: 80),
      );

      expect(update.savedPoint, isNotNull);
      await service.finishTrip(endPoint: fix(second: 60, north: 400));
    });

    test('the same fix is rejected when recording a drive', () async {
      await start(TravelMode.car);

      await service.recordPoint(fix(second: 1, speed: 80));
      final update = await service.recordPoint(
        fix(second: 6, north: 400, speed: 80),
      );

      expect(update.savedPoint, isNull);
      await service.finishTrip(endPoint: fix(second: 60));
    });

    test('a rejected fix is still counted as observed in every mode', () async {
      for (final mode in TravelMode.values) {
        final id = await start(mode);

        for (var i = 1; i <= 4; i++) {
          await service.recordPoint(
            fix(second: i.toDouble(), north: 0.1 * i, speed: 0.1),
          );
        }

        await service.finishTrip(endPoint: fix(second: 60));

        final trip = await TripDao().getById(id);
        expect(
          trip!.observedPointCount,
          greaterThanOrEqualTo(4),
          reason: mode.name,
        );
      }
    });
  });

  group('resuming an interrupted trip', () {
    test(
      'uses the mode the trip was recorded with, not the current one',
      () async {
        final id = await start(TravelMode.train);
        await service.recordPoint(fix(second: 1, speed: 80));

        // Interrupted: the row survives with no end time, the service does not.
        final interrupted = (await TripDao().getById(id))!;
        await service.finishTrip(endPoint: fix(second: 10, north: 800));

        // Reopen it. Whatever Home happens to be showing now is irrelevant —
        // half a trip filtered as a train and half as a walk would be two
        // measurements in one row.
        await service.resumeInterruptedTrip(
          interrupted.copyWith(endTime: null),
        );

        await service.recordPoint(fix(second: 20, speed: 80));
        final update = await service.recordPoint(
          fix(second: 25, north: 400, speed: 80),
        );

        expect(
          update.savedPoint,
          isNotNull,
          reason: 'resumed under car rules, so rail speed was thrown away',
        );

        await service.finishTrip(endPoint: fix(second: 30, north: 400));
      },
    );

    test('a trip with no recorded mode resumes as a drive', () async {
      await service.startTrip(
        name: 'Legacy',
        startPoint: fix(),
        vehicleId: vehicleId,
      );
      final id = service.currentTripId!;
      await service.finishTrip(endPoint: fix(second: 10, north: 100));

      final trip = (await TripDao().getById(id))!.copyWith(endTime: null);
      await service.resumeInterruptedTrip(trip);

      expect(service.isRecording, isTrue);
      expect(service.currentTripId, id);

      await service.finishTrip(endPoint: fix(second: 20, north: 200));
    });
  });
}
