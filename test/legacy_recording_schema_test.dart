import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/database/migrations.dart';
import 'package:car_tracker/database/tables/collections_table.dart';
import 'package:car_tracker/database/tables/location_points_table.dart';
import 'package:car_tracker/database/tables/saved_places_tables.dart';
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
    });
  });

  test(
    'the v14 upgrade preserves trip relationships and opens Favorites',
    () async {
      final db = await openV8();
      addTearDown(db.close);
      await DatabaseMigrations.run(db, 8, 14);
      final car = await addVehicle(db);
      final trip = await addLegacyTrip(db, car);
      final collection = await db.insert(DatabaseConstants.collectionsTable, {
        DatabaseConstants.collectionName: 'Commutes',
        DatabaseConstants.collectionCreatedAt: 1000,
        DatabaseConstants.collectionUpdatedAt: 1000,
      });
      await db.insert(DatabaseConstants.tripCollectionsTable, {
        DatabaseConstants.tripCollectionTripId: trip,
        DatabaseConstants.tripCollectionCollectionId: collection,
      });
      await db.insert(DatabaseConstants.tripSegmentsTable, {
        DatabaseConstants.tripSegmentTripId: trip,
        DatabaseConstants.tripSegmentTravelMode: 'car',
        DatabaseConstants.tripSegmentStartTime: 1000,
      });
      await DatabaseMigrations.run(db, 14, DatabaseConstants.databaseVersion);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(
        (await db.query(
          DatabaseConstants.tripCollectionsTable,
        )).single[DatabaseConstants.tripCollectionTripId],
        trip,
      );
      expect(
        (await db.query(
          DatabaseConstants.tripSegmentsTable,
        )).single[DatabaseConstants.tripSegmentVehicleId],
        car,
      );
      expect(
        (await db.query(SavedPlacesTables.collections)).single['name'],
        'Favorites',
      );
      await db.update(DatabaseConstants.tripsTable, {
        DatabaseConstants.tripVehicleId: null,
      });
      expect(
        (await db.query(
          DatabaseConstants.tripsTable,
        )).single[DatabaseConstants.tripVehicleId],
        isNull,
      );
    },
  );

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

    test(
      'editing a trip preserves its historical recording metadata',
      () async {
        final vehicleId = await addVehicle(db);
        final id = await addLegacyTrip(db, vehicleId);
        await db.update(
          DatabaseConstants.tripsTable,
          {DatabaseConstants.tripTravelMode: 'walking'},
          where: 'id = ?',
          whereArgs: [id],
        );
        final original = (await db.query(DatabaseConstants.tripsTable)).single;
        final trip = Trip.fromMap(original);
        await db.update(
          DatabaseConstants.tripsTable,
          trip.copyWith(name: 'Renamed').toMap(),
          where: 'id = ?',
          whereArgs: [id],
        );
        final saved = (await db.query(DatabaseConstants.tripsTable)).single;
        expect(saved[DatabaseConstants.tripName], 'Renamed');
        expect(saved[DatabaseConstants.tripTravelMode], 'walking');
        expect(saved[DatabaseConstants.tripTotalDistance], 42000.0);
      },
    );
  });
}
