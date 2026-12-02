import 'dart:convert';
import 'dart:io';

import 'package:car_tracker/database/dao/collection_dao.dart';
import 'package:car_tracker/database/dao/trip_dao.dart';
import 'package:car_tracker/database/dao/vehicle_dao.dart';
import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/models/collection.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/services/export/library_backup_service.dart';
import 'package:car_tracker/services/vehicle/fuel_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'portable library backup preserves related records and rolls back a bad restore',
    () async {
      await useIsolatedDatabase('library_backup');
      final folder = await Directory.systemTemp.createTemp(
        'arclo-library-test-',
      );
      addTearDown(() => folder.delete(recursive: true));
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => folder.path);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      const backup = LibraryBackupService();
      final vehicles = VehicleDao();
      final collections = CollectionDao();
      final trips = TripDao();
      final fuel = FuelService.instance;
      final now = DateTime.now();
      final car = await vehicles.insert(const Vehicle(name: 'Camry'));
      final unused = await vehicles.insert(const Vehicle(name: 'Van'));
      final trip = await trips.insert(
        Trip(
          name: 'Drive',
          vehicleId: car,
          createdAt: now,
          endTime: now,
          startLatitude: 0,
          startLongitude: 0,
        ),
      );
      final collection = await collections.insert(
        Collection(name: 'Road trips', createdAt: now, updatedAt: now),
      );
      await collections.addTrip(tripId: trip, collectionId: collection);
      expect(
        (await fuel.addFuelEntry(
          vehicleId: car,
          recordedAt: now,
          odometer: 1000,
          litres: 24,
        )).isSuccess,
        isTrue,
      );

      final exported = await backup.exportBackup();
      final contents = await exported.readAsString();
      await vehicles.delete(unused);
      await trips.delete(trip);
      await backup.restoreBackup(contents);
      expect((await vehicles.getById(unused))!.name, 'Van');
      expect((await collections.getAll()).single.tripCount, 1);

      expect((await fuel.getFuelEntries(car)).single.litres, 24);
      expect((await fuel.getOdometerReadings(car)).single.reading, 1000);

      final malformed = jsonDecode(contents) as Map<String, dynamic>;
      final tables = malformed['tables'] as Map<String, dynamic>;
      final rows = tables[DatabaseConstants.tripsTable] as List;
      (rows.single as Map)[DatabaseConstants.tripVehicleId] = car + 1000;
      await expectLater(
        backup.restoreBackup(jsonEncode(malformed)),
        throwsException,
      );
      expect((await trips.getById(trip))!.vehicleId, car);
      expect((await collections.getAll()).single.tripCount, 1);

      expect((await fuel.correctOdometer(car, 900)).isSuccess, isTrue);
      expect(await fuel.currentOdometerFloor(car), 900);
      expect(
        (await fuel.getOdometerReadings(car)).map((entry) => entry.reading),
        [900, 1000],
      );
    },
  );
}
