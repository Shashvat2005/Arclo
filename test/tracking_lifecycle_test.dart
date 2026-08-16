import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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
    sqfliteFfiInit();
    sqflite.databaseFactory = databaseFactoryFfi;

    // DatabaseHelper caches its connection for the life of the process, so the
    // file has to be cleared before anything opens it.
    await sqflite.databaseFactory.deleteDatabase(
      join(await sqflite.getDatabasesPath(), DatabaseConstants.databaseName),
    );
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

    test('a second start is refused rather than orphaning the first trip', () async {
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
    });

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
