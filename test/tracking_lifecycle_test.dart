import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_database.dart';

LocationPoint point({DateTime? at}) => LocationPoint(
  latitude: 12.9,
  longitude: 77.5,
  altitude: 100,
  speed: 10,
  bearing: 90,
  accuracy: 5,
  timestamp: at ?? DateTime.now(),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await useIsolatedDatabase('tracking_lifecycle');
  });

  group('TripService owns the recording state', () {
    late int vehicleId;

    setUp(() async {
      vehicleId = (await VehicleService.instance.createVehicle(
        const Vehicle(name: 'Camry'),
      ))!;
    });

    tearDown(() async {
      // Never leave a trip open for the next test.
      if (TripService.instance.isRecording) {
        await TripService.instance.finishTrip(endPoint: point());
      }
    });

    test(
      'a second start is refused rather than orphaning the first trip',
      () async {
        await TripService.instance.startTrip(
          name: 'First',
          startPoint: point(),
          vehicleId: vehicleId,
        );

        final before = (await TripService.instance.getTrips()).length;

        await expectLater(
          TripService.instance.startTrip(
            name: 'Second',
            startPoint: point(),
            vehicleId: vehicleId,
          ),
          throwsA(isA<StateError>()),
        );

        // The refusal must not have written anything.
        expect((await TripService.instance.getTrips()).length, before);
        expect(TripService.instance.isRecording, isTrue);
      },
    );

    test('isRecording tracks the trip, not the screen', () async {
      expect(TripService.instance.isRecording, isFalse);

      await TripService.instance.startTrip(
        name: 'Drive',
        startPoint: point(),
        vehicleId: vehicleId,
      );
      expect(TripService.instance.isRecording, isTrue);

      await TripService.instance.finishTrip(endPoint: point());
      expect(TripService.instance.isRecording, isFalse);
    });

    test('finishing twice is harmless', () async {
      await TripService.instance.startTrip(
        name: 'Drive',
        startPoint: point(),
        vehicleId: vehicleId,
      );

      await TripService.instance.finishTrip(endPoint: point());
      final after = (await TripService.instance.getTrips()).length;

      // The second finish has no trip to end and must not throw or duplicate.
      await TripService.instance.finishTrip(endPoint: point());

      expect((await TripService.instance.getTrips()).length, after);
      expect(TripService.instance.isRecording, isFalse);
    });

    test('recording a point without a trip is refused', () async {
      await expectLater(
        TripService.instance.recordPoint(point()),
        throwsA(isA<StateError>()),
      );
    });

    test(
      'finishing clears the service so the next trip starts clean',
      () async {
        await TripService.instance.startTrip(
          name: 'First',
          startPoint: point(),
          vehicleId: vehicleId,
        );
        await TripService.instance.recordPoint(point());
        await TripService.instance.finishTrip(endPoint: point());

        // Nothing of the finished trip may be left holding the service, or the
        // next start is refused and Home is stuck showing a saved trip.
        expect(TripService.instance.isRecording, isFalse);
        expect(TripService.instance.isPaused, isFalse);

        await TripService.instance.startTrip(
          name: 'Second',
          startPoint: point(),
          vehicleId: vehicleId,
        );
        expect(TripService.instance.isRecording, isTrue);

        // And the second trip carries none of the first one's route.
        final update = await TripService.instance.recordPoint(point());
        expect(
          update.accepted,
          isTrue,
          reason: 'a fresh filter accepts the first fix of a new trip',
        );
      },
    );

    test('a paused trip does not carry its pause into the next one', () async {
      await TripService.instance.startTrip(
        name: 'Paused drive',
        startPoint: point(),
        vehicleId: vehicleId,
      );
      TripService.instance.pauseTrip();
      expect(TripService.instance.isPaused, isTrue);

      await TripService.instance.finishTrip(endPoint: point());

      await TripService.instance.startTrip(
        name: 'Next drive',
        startPoint: point(),
        vehicleId: vehicleId,
      );
      expect(TripService.instance.isPaused, isFalse);
    });

    test('a finished trip is immediately visible to Trip History', () async {
      await TripService.instance.startTrip(
        name: 'Visible drive',
        startPoint: point(),
        vehicleId: vehicleId,
      );
      await TripService.instance.recordPoint(point());
      await TripService.instance.finishTrip(
        endPoint: point(at: DateTime.now().add(const Duration(minutes: 5))),
        tripName: 'Visible drive',
      );

      final trips = await TripService.instance.getTrips();
      expect(trips.any((t) => t.name == 'Visible drive'), isTrue);
    });
  });
}
