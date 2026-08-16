import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/database/migrations.dart';
import 'package:car_tracker/database/tables/collections_table.dart';
import 'package:car_tracker/database/tables/fuel_tables.dart';
import 'package:car_tracker/database/tables/location_points_table.dart';
import 'package:car_tracker/database/tables/trips_table.dart';
import 'package:car_tracker/database/tables/vehicles_table.dart';
import 'package:car_tracker/models/fuel_entry.dart';
import 'package:car_tracker/models/odometer_reading.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/legacy_schema.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Local time, matching what a user actually enters and what
/// DateTime.fromMillisecondsSinceEpoch returns on read.
final base = DateTime(2026, 8, 1, 9);

/// A v5 database: everything except the fuel tables.
Future<Database> openV5() {
  return databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: 5,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON;'),
      onCreate: (db, _) async {
        await db.execute(VehiclesTable.createTable);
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
        await db.execute(FuelEntriesTable.createTable);
        await db.execute(OdometerReadingsTable.createTable);
        await DatabaseMigrations.createFuelIndexes(db);
      },
    ),
  );
}

Future<int> addVehicle(
  Database db, {
  String name = 'Camry',
  double? odometer,
  double? economy,
  double? price,
}) {
  return db.insert(DatabaseConstants.vehiclesTable, {
    DatabaseConstants.vehicleName: name,
    DatabaseConstants.vehicleOdometer: odometer,
    DatabaseConstants.vehicleFuelEconomy: economy,
    DatabaseConstants.vehicleFuelPrice: price,
  });
}

Future<int> addFuel(
  Database db,
  int vehicleId, {
  required double odometer,
  required double litres,
  double? price,
  double? total,
  bool full = false,
  DateTime? at,
}) {
  return db.insert(
    DatabaseConstants.fuelEntriesTable,
    FuelEntry(
      vehicleId: vehicleId,
      recordedAt: at ?? base,
      odometer: odometer,
      litres: litres,
      pricePerLitre: price,
      totalCost: total,
      isFullTank: full,
    ).toMap()..remove(DatabaseConstants.fuelEntryId),
  );
}

Future<int> addReading(
  Database db,
  int vehicleId, {
  required double reading,
  required OdometerSource source,
  DateTime? at,
}) {
  return db.insert(DatabaseConstants.odometerReadingsTable, {
    DatabaseConstants.odometerReadingVehicleId: vehicleId,
    DatabaseConstants.odometerReadingValue: reading,
    DatabaseConstants.odometerReadingRecordedAt:
        (at ?? base).millisecondsSinceEpoch,
    DatabaseConstants.odometerReadingSource: source.name,
  });
}

Future<int> countRows(Database db, String table) async {
  final rows = await db.rawQuery('SELECT COUNT(*) AS c FROM $table');
  return rows.first['c'] as int;
}

void main() {
  sqfliteFfiInit();

  group('v6 migration', () {
    late Database db;

    setUp(() async => db = await openV5());
    tearDown(() async => db.close());

    test('preserves vehicles and their fuel configuration', () async {
      await addVehicle(db, name: 'Camry', odometer: 42000, economy: 8.2, price: 3);

      await DatabaseMigrations.run(db, 5, DatabaseConstants.databaseVersion);

      final rows = await db.query(DatabaseConstants.vehiclesTable);
      final vehicle = Vehicle.fromMap(rows.first);

      expect(vehicle.name, 'Camry');
      expect(vehicle.fuelEconomy, 8.2);
      expect(vehicle.fuelPricePerLitre, 3);
      expect(vehicle.odometer, 42000);
    });

    test('preserves existing trips', () async {
      final vehicleId = await addVehicle(db);
      await db.insert(DatabaseConstants.tripsTable, {
        DatabaseConstants.tripName: 'Commute',
        DatabaseConstants.tripVehicleId: vehicleId,
        DatabaseConstants.tripCreatedAt: 1000,
        DatabaseConstants.tripStartLatitude: 0.0,
        DatabaseConstants.tripStartLongitude: 0.0,
      });

      await DatabaseMigrations.run(db, 5, DatabaseConstants.databaseVersion);

      expect(await countRows(db, DatabaseConstants.tripsTable), 1);
    });

    test('creates both tables empty', () async {
      await DatabaseMigrations.run(db, 5, DatabaseConstants.databaseVersion);

      expect(await countRows(db, DatabaseConstants.fuelEntriesTable), 0);
      expect(await countRows(db, DatabaseConstants.odometerReadingsTable), 0);
    });

    test('the migrated schema accepts fuel entries', () async {
      final vehicleId = await addVehicle(db);
      await DatabaseMigrations.run(db, 5, DatabaseConstants.databaseVersion);

      await addFuel(db, vehicleId, odometer: 42100, litres: 42.3, full: true);

      expect(await countRows(db, DatabaseConstants.fuelEntriesTable), 1);
    });
  });

  group('fuel entries', () {
    late Database db;
    late int vehicleId;

    setUp(() async {
      db = await openCurrent();
      vehicleId = await addVehicle(db);
    });
    tearDown(() async => db.close());

    test('round-trip through the database', () async {
      await addFuel(
        db,
        vehicleId,
        odometer: 43102,
        litres: 42.3,
        price: 3.05,
        total: 42.3 * 3.05,
        full: true,
        at: base,
      );

      final rows = await db.query(DatabaseConstants.fuelEntriesTable);
      final entry = FuelEntry.fromMap(rows.first);

      expect(entry.vehicleId, vehicleId);
      expect(entry.odometer, 43102);
      expect(entry.litres, 42.3);
      expect(entry.pricePerLitre, 3.05);
      expect(entry.totalCost, closeTo(129.015, 0.001));
      expect(entry.isFullTank, isTrue);
      expect(entry.recordedAt, base);
    });

    test('price and total are optional', () async {
      await addFuel(db, vehicleId, odometer: 100, litres: 20);

      final entry = FuelEntry.fromMap(
        (await db.query(DatabaseConstants.fuelEntriesTable)).first,
      );

      expect(entry.pricePerLitre, isNull);
      expect(entry.totalCost, isNull);
      expect(entry.effectiveTotalCost, isNull);
      expect(entry.isFullTank, isFalse);
    });

    test('effective total derives from price when no total was stored', () {
      final entry = FuelEntry(
        vehicleId: 1,
        recordedAt: base,
        odometer: 100,
        litres: 10,
        pricePerLitre: 3,
      );
      expect(entry.effectiveTotalCost, closeTo(30, 0.0001));
    });

    test('a stored total wins over the derived one', () {
      final entry = FuelEntry(
        vehicleId: 1,
        recordedAt: base,
        odometer: 100,
        litres: 10,
        pricePerLitre: 3,
        totalCost: 25,
      );
      // A manually supplied total is preserved rather than overwritten.
      expect(entry.effectiveTotalCost, 25);
      expect(entry.effectivePricePerLitre, 3);
    });

    test('price derives from a total when only the total is known', () {
      final entry = FuelEntry(
        vehicleId: 1,
        recordedAt: base,
        odometer: 100,
        litres: 10,
        totalCost: 40,
      );
      expect(entry.effectivePricePerLitre, closeTo(4, 0.0001));
    });

    test('multiple entries are returned newest first', () async {
      await addFuel(
        db,
        vehicleId,
        odometer: 100,
        litres: 10,
        at: base.subtract(const Duration(days: 14)),
      );
      await addFuel(db, vehicleId, odometer: 300, litres: 30, at: base);
      await addFuel(
        db,
        vehicleId,
        odometer: 200,
        litres: 20,
        at: base.subtract(const Duration(days: 7)),
      );

      final rows = await db.query(
        DatabaseConstants.fuelEntriesTable,
        orderBy: '${DatabaseConstants.fuelEntryRecordedAt} DESC',
      );
      final entries = rows.map(FuelEntry.fromMap).toList();

      expect(entries.map((e) => e.odometer), [300, 200, 100]);
    });

    test('deleting an entry leaves the others', () async {
      final first = await addFuel(db, vehicleId, odometer: 100, litres: 10);
      await addFuel(db, vehicleId, odometer: 200, litres: 20);

      await db.delete(
        DatabaseConstants.fuelEntriesTable,
        where: '${DatabaseConstants.fuelEntryId} = ?',
        whereArgs: [first],
      );

      expect(await countRows(db, DatabaseConstants.fuelEntriesTable), 1);
    });

    test('vehicles keep their fuel histories separate', () async {
      final other = await addVehicle(db, name: 'City');
      await addFuel(db, vehicleId, odometer: 100, litres: 10);
      await addFuel(db, other, odometer: 500, litres: 50);

      final mine = await db.query(
        DatabaseConstants.fuelEntriesTable,
        where: '${DatabaseConstants.fuelEntryVehicleId} = ?',
        whereArgs: [vehicleId],
      );

      expect(mine, hasLength(1));
      expect(FuelEntry.fromMap(mine.first).litres, 10);
    });

    test('deleting a vehicle cascades to its fuel entries', () async {
      await addFuel(db, vehicleId, odometer: 100, litres: 10);
      await addReading(
        db,
        vehicleId,
        reading: 100,
        source: OdometerSource.fuelFill,
      );

      await db.delete(
        DatabaseConstants.vehiclesTable,
        where: '${DatabaseConstants.vehicleId} = ?',
        whereArgs: [vehicleId],
      );

      expect(await countRows(db, DatabaseConstants.fuelEntriesTable), 0);
      expect(await countRows(db, DatabaseConstants.odometerReadingsTable), 0);
    });

    test('fuel records never touch trips', () async {
      await db.insert(DatabaseConstants.tripsTable, {
        DatabaseConstants.tripName: 'Trip',
        DatabaseConstants.tripVehicleId: vehicleId,
        DatabaseConstants.tripCreatedAt: 1000,
        DatabaseConstants.tripStartLatitude: 0.0,
        DatabaseConstants.tripStartLongitude: 0.0,
      });
      final fuelId = await addFuel(db, vehicleId, odometer: 100, litres: 10);

      await db.delete(
        DatabaseConstants.fuelEntriesTable,
        where: '${DatabaseConstants.fuelEntryId} = ?',
        whereArgs: [fuelId],
      );

      expect(await countRows(db, DatabaseConstants.tripsTable), 1);
    });
  });

  group('odometer history', () {
    late Database db;
    late int vehicleId;

    setUp(() async {
      db = await openCurrent();
      vehicleId = await addVehicle(db);
    });
    tearDown(() async => db.close());

    test('sources round-trip', () async {
      await addReading(
        db,
        vehicleId,
        reading: 42201,
        source: OdometerSource.manual,
      );
      await addReading(
        db,
        vehicleId,
        reading: 42611,
        source: OdometerSource.fuelFill,
      );

      final rows = await db.query(
        DatabaseConstants.odometerReadingsTable,
        orderBy: DatabaseConstants.odometerReadingValue,
      );
      final readings = rows.map(OdometerReading.fromMap).toList();

      expect(readings.first.source, OdometerSource.manual);
      expect(readings.last.source, OdometerSource.fuelFill);
    });

    test('history is ordered newest first', () async {
      await addReading(
        db,
        vehicleId,
        reading: 100,
        source: OdometerSource.manual,
        at: base.subtract(const Duration(days: 30)),
      );
      await addReading(
        db,
        vehicleId,
        reading: 300,
        source: OdometerSource.fuelFill,
        at: base,
      );
      await addReading(
        db,
        vehicleId,
        reading: 200,
        source: OdometerSource.fuelFill,
        at: base.subtract(const Duration(days: 10)),
      );

      final rows = await db.query(
        DatabaseConstants.odometerReadingsTable,
        orderBy: '${DatabaseConstants.odometerReadingRecordedAt} DESC',
      );

      expect(
        rows.map((r) => OdometerReading.fromMap(r).reading),
        [300, 200, 100],
      );
    });

    test('an unknown source degrades to manual', () async {
      await db.insert(DatabaseConstants.odometerReadingsTable, {
        DatabaseConstants.odometerReadingVehicleId: vehicleId,
        DatabaseConstants.odometerReadingValue: 100.0,
        DatabaseConstants.odometerReadingRecordedAt: 1000,
        DatabaseConstants.odometerReadingSource: 'satellite',
      });

      final reading = OdometerReading.fromMap(
        (await db.query(DatabaseConstants.odometerReadingsTable)).first,
      );
      expect(reading.source, OdometerSource.manual);
    });

    test('older readings are never rewritten by newer ones', () async {
      await addReading(
        db,
        vehicleId,
        reading: 100,
        source: OdometerSource.manual,
      );
      await addReading(
        db,
        vehicleId,
        reading: 200,
        source: OdometerSource.fuelFill,
      );

      expect(await countRows(db, DatabaseConstants.odometerReadingsTable), 2);
    });
  });
}
