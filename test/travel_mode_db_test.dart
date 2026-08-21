import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/database/migrations.dart';
import 'package:car_tracker/database/tables/collections_table.dart';
import 'package:car_tracker/database/tables/location_points_table.dart';
import 'package:car_tracker/database/tables/stops_table.dart';
import 'package:car_tracker/database/tables/trips_table.dart';
import 'package:car_tracker/database/tables/vehicles_table.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/legacy_schema.dart';

/// A v8 database: everything except the travel-mode column.
Future<Database> openV8() {
  return databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: 8,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON;'),
      onCreate: (db, _) async {
        await db.execute(VehiclesTable.createTable);
        await db.execute(tripsTablePreV9);
        await db.execute(LocationPointsTable.createTable);
        await db.execute(CollectionsTable.createTable);
        await db.execute(TripCollectionsTable.createTable);
        await db.execute(StopsTable.createTable);
      },
    ),
  );
}

/// A v5 database: the trips table as it stood three migrations ago.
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
        await db.execute(StopsTable.createTable);
      },
    ),
  );
}

Future<int> addVehicle(Database db) => db.insert(
  DatabaseConstants.vehiclesTable,
  {DatabaseConstants.vehicleName: 'Camry'},
);

/// A trip row as v8 wrote them, with real statistics on it.
Future<int> addLegacyTrip(Database db, int vehicleId) {
  return db.insert(DatabaseConstants.tripsTable, {
    DatabaseConstants.tripName: 'Commute',
    DatabaseConstants.tripVehicleId: vehicleId,
    DatabaseConstants.tripCreatedAt: 1000,
    DatabaseConstants.tripStartLatitude: 12.9,
    DatabaseConstants.tripStartLongitude: 77.5,
    DatabaseConstants.tripTotalDistance: 42000.0,
    DatabaseConstants.tripTotalDuration: 3600,
    DatabaseConstants.tripMovingDuration: 3000,
    DatabaseConstants.tripMaxSpeed: 30.0,
  });
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('the v9 migration', () {
    late Database db;

    setUp(() async => db = await openV8());
    tearDown(() async => db.close());

    test('adds the column without disturbing existing trips', () async {
      final vehicleId = await addVehicle(db);
      await addLegacyTrip(db, vehicleId);

      await DatabaseMigrations.run(db, 8, DatabaseConstants.databaseVersion);

      final rows = await db.query(DatabaseConstants.tripsTable);
      expect(rows, hasLength(1));

      final trip = Trip.fromMap(rows.first);
      expect(trip.name, 'Commute');
      expect(trip.totalDistance, 42000.0);
      expect(trip.movingDuration, 3000.0);
      expect(trip.maxSpeed, 30.0);
    });

    test(
      'an old trip has no recorded mode, which is not the same as car',
      () async {
        final vehicleId = await addVehicle(db);
        await addLegacyTrip(db, vehicleId);

        await DatabaseMigrations.run(db, 8, DatabaseConstants.databaseVersion);

        final rows = await db.query(DatabaseConstants.tripsTable);
        final trip = Trip.fromMap(rows.first);

        // Null: nobody chose a mode, because there was nothing to choose.
        expect(trip.travelMode, isNull);
        // Presented as a drive, which is honest — the app recorded nothing else.
        expect(trip.resolvedTravelMode, TravelMode.car);
      },
    );

    test('no existing statistic is rewritten', () async {
      // The old numbers were measured under the car profile. Recomputing them
      // under any other one would be inventing data about a drive that has
      // already happened.
      final vehicleId = await addVehicle(db);
      await addLegacyTrip(db, vehicleId);

      final before = (await db.query(DatabaseConstants.tripsTable)).first;
      await DatabaseMigrations.run(db, 8, DatabaseConstants.databaseVersion);
      final after = (await db.query(DatabaseConstants.tripsTable)).first;

      for (final key in before.keys) {
        expect(after[key], before[key], reason: key);
      }
    });

    test('the migrated schema stores a mode on new trips', () async {
      final vehicleId = await addVehicle(db);
      await DatabaseMigrations.run(db, 8, DatabaseConstants.databaseVersion);

      await db.insert(
        DatabaseConstants.tripsTable,
        Trip(
          name: 'Walk',
          vehicleId: vehicleId,
          createdAt: DateTime(2026, 8, 20),
          startLatitude: 0,
          startLongitude: 0,
          travelMode: TravelMode.walking,
        ).toMap()..remove(DatabaseConstants.tripId),
      );

      final rows = await db.query(
        DatabaseConstants.tripsTable,
        where: '${DatabaseConstants.tripName} = ?',
        whereArgs: ['Walk'],
      );

      expect(Trip.fromMap(rows.first).travelMode, TravelMode.walking);
    });
  });

  group('an install several versions behind', () {
    late Database db;

    setUp(() async => db = await openV5());
    tearDown(() async => db.close());

    test('climbs the whole ladder and arrives with the column', () async {
      final vehicleId = await addVehicle(db);
      await addLegacyTrip(db, vehicleId);

      await DatabaseMigrations.run(db, 5, DatabaseConstants.databaseVersion);

      final columns = await db.rawQuery(
        'PRAGMA table_info(${DatabaseConstants.tripsTable})',
      );
      expect(
        columns.map((c) => c['name']),
        contains(DatabaseConstants.tripTravelMode),
      );

      final trip = Trip.fromMap(
        (await db.query(DatabaseConstants.tripsTable)).first,
      );
      expect(trip.name, 'Commute');
      expect(trip.totalDistance, 42000.0);
      expect(trip.travelMode, isNull);
      expect(trip.resolvedTravelMode, TravelMode.car);
    });
  });

  group('a fresh installation', () {
    late Database db;

    setUp(() async => db = await openCurrent());
    tearDown(() async => db.close());

    test('has the column from the start', () async {
      final columns = await db.rawQuery(
        'PRAGMA table_info(${DatabaseConstants.tripsTable})',
      );

      expect(
        columns.map((c) => c['name']),
        contains(DatabaseConstants.tripTravelMode),
      );
    });

    test('every mode round-trips through the database', () async {
      final vehicleId = await addVehicle(db);

      for (final mode in TravelMode.values) {
        await db.insert(
          DatabaseConstants.tripsTable,
          Trip(
            name: mode.name,
            vehicleId: vehicleId,
            createdAt: DateTime(2026, 8, 20),
            startLatitude: 0,
            startLongitude: 0,
            travelMode: mode,
          ).toMap()..remove(DatabaseConstants.tripId),
        );

        final rows = await db.query(
          DatabaseConstants.tripsTable,
          where: '${DatabaseConstants.tripName} = ?',
          whereArgs: [mode.name],
        );

        expect(Trip.fromMap(rows.first).travelMode, mode, reason: mode.name);
      }
    });

    test('a mode this build does not recognise reads as none', () async {
      final vehicleId = await addVehicle(db);

      await db.insert(DatabaseConstants.tripsTable, {
        DatabaseConstants.tripName: 'Future',
        DatabaseConstants.tripVehicleId: vehicleId,
        DatabaseConstants.tripCreatedAt: 1000,
        DatabaseConstants.tripStartLatitude: 0.0,
        DatabaseConstants.tripStartLongitude: 0.0,
        DatabaseConstants.tripTravelMode: 'hovercraft',
      });

      final rows = await db.query(
        DatabaseConstants.tripsTable,
        where: '${DatabaseConstants.tripName} = ?',
        whereArgs: ['Future'],
      );

      // Reading it as car would be a guess; reading it as "not recorded" is
      // what actually happened from this build's point of view.
      expect(Trip.fromMap(rows.first).travelMode, isNull);
    });
  });
}
