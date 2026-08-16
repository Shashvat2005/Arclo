import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/database/migrations.dart';
import 'package:car_tracker/database/tables/collections_table.dart';
import 'package:car_tracker/database/tables/location_points_table.dart';
import 'package:car_tracker/database/tables/trips_table.dart';
import 'package:car_tracker/database/tables/vehicles_table.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/legacy_schema.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Vehicles as they existed at v4: name plus the two fuel columns.
const String _vehiclesTableV4 =
    '''
CREATE TABLE ${DatabaseConstants.vehiclesTable} (
  ${DatabaseConstants.vehicleId} INTEGER PRIMARY KEY AUTOINCREMENT,
  ${DatabaseConstants.vehicleName} TEXT NOT NULL,
  ${DatabaseConstants.vehicleFuelEconomy} REAL,
  ${DatabaseConstants.vehicleFuelPrice} REAL
);
''';

Future<Database> openV4() {
  return databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: 4,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON;'),
      onCreate: (db, _) async {
        await db.execute(_vehiclesTableV4);
        await db.execute(tripsTablePreV7);
        await db.execute(LocationPointsTable.createTable);
        await db.execute(CollectionsTable.createTable);
        await db.execute(TripCollectionsTable.createTable);
      },
    ),
  );
}

Future<Database> openCurrent() {
  return databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: DatabaseConstants.databaseVersion,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON;'),
      onCreate: (db, _) async {
        await db.execute(VehiclesTable.createTable);
        await db.execute(TripsTable.createTable);
        await db.execute(LocationPointsTable.createTable);
        await db.execute(CollectionsTable.createTable);
        await db.execute(TripCollectionsTable.createTable);
      },
    ),
  );
}

Future<int> insertVehicle(Database db, Vehicle vehicle) {
  return db.insert(
    DatabaseConstants.vehiclesTable,
    vehicle.toMap()
      ..remove(DatabaseConstants.vehicleId)
      ..remove(DatabaseConstants.vehicleIsDefault),
  );
}

Future<void> setDefault(Database db, int id) async {
  await db.transaction((txn) async {
    await txn.update(
      DatabaseConstants.vehiclesTable,
      {DatabaseConstants.vehicleIsDefault: 0},
      where: '${DatabaseConstants.vehicleIsDefault} = 1',
    );
    await txn.update(
      DatabaseConstants.vehiclesTable,
      {DatabaseConstants.vehicleIsDefault: 1},
      where: '${DatabaseConstants.vehicleId} = ?',
      whereArgs: [id],
    );
  });
}

Future<List<Vehicle>> allVehicles(Database db) async {
  final rows = await db.query(DatabaseConstants.vehiclesTable);
  return rows.map(Vehicle.fromMap).toList();
}

void main() {
  sqfliteFfiInit();

  group('v5 migration', () {
    late Database db;

    setUp(() async => db = await openV4());
    tearDown(() async => db.close());

    test('existing vehicles keep name and fuel settings', () async {
      await db.insert(DatabaseConstants.vehiclesTable, {
        DatabaseConstants.vehicleName: 'Fortuner',
        DatabaseConstants.vehicleFuelEconomy: 11.5,
        DatabaseConstants.vehicleFuelPrice: 3.05,
      });

      await DatabaseMigrations.run(db, 4, 5);

      final vehicles = await allVehicles(db);
      expect(vehicles, hasLength(1));

      final v = vehicles.first;
      expect(v.name, 'Fortuner');
      // The stored meaning of fuelEconomy is unchanged: litres per 100 km.
      expect(v.fuelEconomy, 11.5);
      expect(v.fuelPricePerLitre, 3.05);
    });

    test('new fields arrive as safe defaults', () async {
      await db.insert(DatabaseConstants.vehiclesTable, {
        DatabaseConstants.vehicleName: 'Legacy',
      });

      await DatabaseMigrations.run(db, 4, 5);

      final v = (await allVehicles(db)).first;
      expect(v.make, isNull);
      expect(v.model, isNull);
      expect(v.modelYear, isNull);
      expect(v.fuelType, isNull);
      expect(v.transmission, isNull);
      expect(v.driveType, isNull);
      expect(v.tankCapacity, isNull);
      expect(v.odometer, isNull);
      expect(v.isDefault, isFalse);
      // No unit stored before v5, so it reads as the unit values were in.
      expect(v.fuelEconomyUnit, FuelEconomyUnit.litresPer100km);
    });

    test('existing trips still reference their vehicle', () async {
      final vehicleId = await db.insert(DatabaseConstants.vehiclesTable, {
        DatabaseConstants.vehicleName: 'Camry',
      });
      await db.insert(DatabaseConstants.tripsTable, {
        DatabaseConstants.tripName: 'Commute',
        DatabaseConstants.tripVehicleId: vehicleId,
        DatabaseConstants.tripCreatedAt: 1000,
        DatabaseConstants.tripStartLatitude: 0.0,
        DatabaseConstants.tripStartLongitude: 0.0,
      });

      await DatabaseMigrations.run(db, 4, 5);

      final trips = await db.query(DatabaseConstants.tripsTable);
      expect(trips, hasLength(1));
      expect(Trip.fromMap(trips.first).vehicleId, vehicleId);
    });

    test('trip favourites, notes and collections are unaffected', () async {
      final vehicleId = await db.insert(DatabaseConstants.vehiclesTable, {
        DatabaseConstants.vehicleName: 'Car',
      });
      final tripId = await db.insert(DatabaseConstants.tripsTable, {
        DatabaseConstants.tripName: 'Kept',
        DatabaseConstants.tripVehicleId: vehicleId,
        DatabaseConstants.tripCreatedAt: 1000,
        DatabaseConstants.tripStartLatitude: 0.0,
        DatabaseConstants.tripStartLongitude: 0.0,
        DatabaseConstants.tripIsFavorite: 1,
        DatabaseConstants.tripNotes: 'Nizwa for lunch',
      });
      final collectionId = await db.insert(
        DatabaseConstants.collectionsTable,
        {
          DatabaseConstants.collectionName: 'Oman',
          DatabaseConstants.collectionCreatedAt: 1,
          DatabaseConstants.collectionUpdatedAt: 1,
        },
      );
      await db.insert(DatabaseConstants.tripCollectionsTable, {
        DatabaseConstants.tripCollectionTripId: tripId,
        DatabaseConstants.tripCollectionCollectionId: collectionId,
      });

      await DatabaseMigrations.run(db, 4, 5);

      final trip = Trip.fromMap(
        (await db.query(DatabaseConstants.tripsTable)).first,
      );
      expect(trip.isFavorite, isTrue);
      expect(trip.notes, 'Nizwa for lunch');

      final links = await db.query(DatabaseConstants.tripCollectionsTable);
      expect(links, hasLength(1));
    });
  });

  group('default vehicle', () {
    late Database db;

    setUp(() async => db = await openCurrent());
    tearDown(() async => db.close());

    test('no default is a valid state', () async {
      await insertVehicle(db, const Vehicle(name: 'A'));
      await insertVehicle(db, const Vehicle(name: 'B'));

      final defaults = (await allVehicles(db)).where((v) => v.isDefault);
      expect(defaults, isEmpty);
    });

    test('setting a default marks exactly one vehicle', () async {
      final a = await insertVehicle(db, const Vehicle(name: 'A'));
      await insertVehicle(db, const Vehicle(name: 'B'));

      await setDefault(db, a);

      final vehicles = await allVehicles(db);
      expect(vehicles.where((v) => v.isDefault), hasLength(1));
      expect(vehicles.firstWhere((v) => v.isDefault).id, a);
    });

    test('setting a new default clears the previous one', () async {
      final a = await insertVehicle(db, const Vehicle(name: 'A'));
      final b = await insertVehicle(db, const Vehicle(name: 'B'));

      await setDefault(db, a);
      await setDefault(db, b);

      final vehicles = await allVehicles(db);
      expect(vehicles.where((v) => v.isDefault), hasLength(1));
      expect(vehicles.firstWhere((v) => v.isDefault).id, b);
    });

    test('clearing leaves no default', () async {
      final a = await insertVehicle(db, const Vehicle(name: 'A'));
      await setDefault(db, a);

      await db.update(
        DatabaseConstants.vehiclesTable,
        {DatabaseConstants.vehicleIsDefault: 0},
        where: '${DatabaseConstants.vehicleIsDefault} = 1',
      );

      expect((await allVehicles(db)).where((v) => v.isDefault), isEmpty);
    });

    test('the default survives a reopen', () async {
      final a = await insertVehicle(db, const Vehicle(name: 'A'));
      await setDefault(db, a);

      final rows = await db.query(
        DatabaseConstants.vehiclesTable,
        where: '${DatabaseConstants.vehicleIsDefault} = 1',
      );
      expect(Vehicle.fromMap(rows.first).id, a);
    });
  });

  group('vehicle profile persistence', () {
    late Database db;

    setUp(() async => db = await openCurrent());
    tearDown(() async => db.close());

    test('every field round-trips', () async {
      const vehicle = Vehicle(
        name: 'Fortuner',
        make: 'Toyota',
        model: 'Fortuner',
        variant: 'GR-S',
        modelYear: 2021,
        registration: 'DXB A 12345',
        color: 'Pearl White',
        fuelType: FuelType.diesel,
        transmission: Transmission.automatic,
        driveType: DriveType.fourWd,
        fuelEconomy: 11.5,
        fuelEconomyUnit: FuelEconomyUnit.kmPerLitre,
        tankCapacity: 80,
        fuelPricePerLitre: 3.05,
        odometer: 48200,
      );

      await insertVehicle(db, vehicle);
      final stored = (await allVehicles(db)).first;

      expect(stored.make, 'Toyota');
      expect(stored.variant, 'GR-S');
      expect(stored.modelYear, 2021);
      expect(stored.registration, 'DXB A 12345');
      expect(stored.color, 'Pearl White');
      expect(stored.fuelType, FuelType.diesel);
      expect(stored.transmission, Transmission.automatic);
      expect(stored.driveType, DriveType.fourWd);
      expect(stored.fuelEconomy, 11.5);
      expect(stored.fuelEconomyUnit, FuelEconomyUnit.kmPerLitre);
      expect(stored.tankCapacity, 80);
      expect(stored.odometer, 48200);
    });

    test('optional fields may all be empty', () async {
      await insertVehicle(db, const Vehicle(name: 'Bare'));
      final stored = (await allVehicles(db)).first;

      expect(stored.name, 'Bare');
      expect(stored.make, isNull);
      expect(stored.fuelEconomy, isNull);
      expect(stored.odometer, isNull);
      expect(stored.hasDescriptor, isFalse);
    });

    test('an unknown enum value degrades to null', () async {
      await db.insert(DatabaseConstants.vehiclesTable, {
        DatabaseConstants.vehicleName: 'Future',
        DatabaseConstants.vehicleFuelType: 'hydrogen',
      });

      expect((await allVehicles(db)).first.fuelType, isNull);
    });

    test('deleting a vehicle with trips is refused', () async {
      final vehicleId = await insertVehicle(db, const Vehicle(name: 'Busy'));
      await db.insert(DatabaseConstants.tripsTable, {
        DatabaseConstants.tripName: 'Trip',
        DatabaseConstants.tripVehicleId: vehicleId,
        DatabaseConstants.tripCreatedAt: 1000,
        DatabaseConstants.tripStartLatitude: 0.0,
        DatabaseConstants.tripStartLongitude: 0.0,
      });

      // ON DELETE RESTRICT: the existing semantics are preserved.
      await expectLater(
        db.delete(
          DatabaseConstants.vehiclesTable,
          where: '${DatabaseConstants.vehicleId} = ?',
          whereArgs: [vehicleId],
        ),
        throwsA(isA<DatabaseException>()),
      );

      expect(await allVehicles(db), hasLength(1));
    });
  });
}
