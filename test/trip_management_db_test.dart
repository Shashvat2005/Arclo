import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/database/migrations.dart';
import 'package:car_tracker/database/tables/collections_table.dart';
import 'package:car_tracker/database/tables/location_points_table.dart';
import 'package:car_tracker/database/tables/trips_table.dart';
import 'package:car_tracker/database/tables/vehicles_table.dart';
import 'package:car_tracker/models/collection.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Vehicles as they existed at v3: name plus the two fuel columns.
const String _vehiclesTableV3 =
    '''
CREATE TABLE ${DatabaseConstants.vehiclesTable} (
  ${DatabaseConstants.vehicleId} INTEGER PRIMARY KEY AUTOINCREMENT,
  ${DatabaseConstants.vehicleName} TEXT NOT NULL,
  ${DatabaseConstants.vehicleFuelEconomy} REAL,
  ${DatabaseConstants.vehicleFuelPrice} REAL
);
''';

/// Schema as it existed at v3, used to prove the later migrations are
/// non-destructive for a library that already has trips.
const String _tripsTableV3 =
    '''
CREATE TABLE ${DatabaseConstants.tripsTable} (
  ${DatabaseConstants.tripId} INTEGER PRIMARY KEY AUTOINCREMENT,
  ${DatabaseConstants.tripName} TEXT NOT NULL,
  ${DatabaseConstants.tripVehicleId} INTEGER NOT NULL,
  ${DatabaseConstants.tripStartTime} INTEGER,
  ${DatabaseConstants.tripEndTime} INTEGER,
  ${DatabaseConstants.tripCreatedAt} INTEGER NOT NULL,
  ${DatabaseConstants.tripStartLatitude} REAL NOT NULL,
  ${DatabaseConstants.tripStartLongitude} REAL NOT NULL,
  ${DatabaseConstants.tripEndLatitude} REAL,
  ${DatabaseConstants.tripEndLongitude} REAL,
  ${DatabaseConstants.tripTotalDistance} REAL,
  ${DatabaseConstants.tripTotalDuration} INTEGER,
  ${DatabaseConstants.tripMovingDuration} INTEGER,
  ${DatabaseConstants.tripStopDuration} INTEGER,
  ${DatabaseConstants.tripAverageSpeed} REAL,
  ${DatabaseConstants.tripMovingAverageSpeed} REAL,
  ${DatabaseConstants.tripMaxSpeed} REAL,
  ${DatabaseConstants.tripMaxElevation} REAL,
  ${DatabaseConstants.tripMinElevation} REAL,
  ${DatabaseConstants.tripPointCount} INTEGER,
  FOREIGN KEY (${DatabaseConstants.tripVehicleId})
    REFERENCES ${DatabaseConstants.vehiclesTable}(${DatabaseConstants.vehicleId})
    ON DELETE RESTRICT
);
''';

/// Fresh v4 database.
Future<Database> openCurrent() async {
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
        await DatabaseMigrations.createCollectionIndexes(db);
      },
    ),
  );
}

Future<int> insertVehicle(Database db, {String name = 'Car'}) {
  return db.insert(DatabaseConstants.vehiclesTable, {
    DatabaseConstants.vehicleName: name,
  });
}

Future<int> insertTrip(
  Database db,
  int vehicleId, {
  String name = 'Trip',
  bool favorite = false,
  String? notes,
}) {
  return db.insert(DatabaseConstants.tripsTable, {
    DatabaseConstants.tripName: name,
    DatabaseConstants.tripVehicleId: vehicleId,
    DatabaseConstants.tripCreatedAt: DateTime.now().millisecondsSinceEpoch,
    DatabaseConstants.tripStartLatitude: 0.0,
    DatabaseConstants.tripStartLongitude: 0.0,
    DatabaseConstants.tripIsFavorite: favorite ? 1 : 0,
    DatabaseConstants.tripNotes: notes,
  });
}

Future<int> insertCollection(Database db, String name) {
  final now = DateTime.now().millisecondsSinceEpoch;
  return db.insert(DatabaseConstants.collectionsTable, {
    DatabaseConstants.collectionName: name,
    DatabaseConstants.collectionCreatedAt: now,
    DatabaseConstants.collectionUpdatedAt: now,
  });
}

Future<void> link(Database db, int tripId, int collectionId) {
  return db.insert(DatabaseConstants.tripCollectionsTable, {
    DatabaseConstants.tripCollectionTripId: tripId,
    DatabaseConstants.tripCollectionCollectionId: collectionId,
  }, conflictAlgorithm: ConflictAlgorithm.ignore);
}

Future<int> countRows(Database db, String table) async {
  final result = await db.rawQuery('SELECT COUNT(*) AS c FROM $table');
  return result.first['c'] as int;
}

void main() {
  sqfliteFfiInit();

  group('migration from v3', () {
    late Database db;

    setUp(() async {
      // Build a v3 database holding a trip, then upgrade it.
      db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 3,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON;'),
          onCreate: (db, _) async {
            await db.execute(_vehiclesTableV3);
            await db.execute(_tripsTableV3);
            await db.execute(LocationPointsTable.createTable);
          },
        ),
      );
    });

    tearDown(() async => db.close());

    test('existing trips survive and gain safe defaults', () async {
      final vehicleId = await insertVehicle(db);
      await db.insert(DatabaseConstants.tripsTable, {
        DatabaseConstants.tripName: 'Legacy drive',
        DatabaseConstants.tripVehicleId: vehicleId,
        DatabaseConstants.tripCreatedAt: 1000,
        DatabaseConstants.tripStartLatitude: 25.2,
        DatabaseConstants.tripStartLongitude: 55.2,
        DatabaseConstants.tripTotalDistance: 4321.0,
      });

      await DatabaseMigrations.run(db, 3, DatabaseConstants.databaseVersion);

      final rows = await db.query(DatabaseConstants.tripsTable);
      expect(rows, hasLength(1));

      final trip = Trip.fromMap(rows.first);
      expect(trip.name, 'Legacy drive');
      expect(trip.totalDistance, 4321.0);
      // New columns default rather than nulling the row.
      expect(trip.isFavorite, isFalse);
      expect(trip.notes, isNull);
    });

    test('creates the collection tables empty', () async {
      await DatabaseMigrations.run(db, 3, DatabaseConstants.databaseVersion);

      expect(await countRows(db, DatabaseConstants.collectionsTable), 0);
      expect(await countRows(db, DatabaseConstants.tripCollectionsTable), 0);
    });

    test('migrated database accepts favourites and notes', () async {
      final vehicleId = await insertVehicle(db);
      await DatabaseMigrations.run(db, 3, DatabaseConstants.databaseVersion);

      final tripId = await insertTrip(
        db,
        vehicleId,
        favorite: true,
        notes: 'Line one\nLine two',
      );

      final rows = await db.query(
        DatabaseConstants.tripsTable,
        where: '${DatabaseConstants.tripId} = ?',
        whereArgs: [tripId],
      );
      final trip = Trip.fromMap(rows.first);

      expect(trip.isFavorite, isTrue);
      expect(trip.notes, 'Line one\nLine two');
    });
  });

  group('trip metadata persistence', () {
    late Database db;
    late int vehicleId;

    setUp(() async {
      db = await openCurrent();
      vehicleId = await insertVehicle(db);
    });

    tearDown(() async => db.close());

    test('favourite and notes round-trip through the database', () async {
      final tripId = await insertTrip(db, vehicleId);

      await db.update(
        DatabaseConstants.tripsTable,
        {
          DatabaseConstants.tripIsFavorite: 1,
          DatabaseConstants.tripNotes: 'Nizwa for lunch.\nGPS was excellent.',
        },
        where: '${DatabaseConstants.tripId} = ?',
        whereArgs: [tripId],
      );

      final rows = await db.query(
        DatabaseConstants.tripsTable,
        where: '${DatabaseConstants.tripId} = ?',
        whereArgs: [tripId],
      );
      final trip = Trip.fromMap(rows.first);

      expect(trip.isFavorite, isTrue);
      // Line breaks must survive storage.
      expect(trip.notes, contains('\n'));
    });

    test('rename persists', () async {
      final tripId = await insertTrip(db, vehicleId, name: 'Old name');

      await db.update(
        DatabaseConstants.tripsTable,
        {DatabaseConstants.tripName: 'Oman road trip'},
        where: '${DatabaseConstants.tripId} = ?',
        whereArgs: [tripId],
      );

      final rows = await db.query(DatabaseConstants.tripsTable);
      expect(Trip.fromMap(rows.first).name, 'Oman road trip');
    });

    test('a trip defaults to not favourite with no note', () async {
      await insertTrip(db, vehicleId);
      final rows = await db.query(DatabaseConstants.tripsTable);
      final trip = Trip.fromMap(rows.first);

      expect(trip.isFavorite, isFalse);
      expect(trip.notes, isNull);
    });
  });

  group('collections', () {
    late Database db;
    late int vehicleId;

    setUp(() async {
      db = await openCurrent();
      vehicleId = await insertVehicle(db);
    });

    tearDown(() async => db.close());

    test('create, rename and delete', () async {
      final id = await insertCollection(db, 'Weekend Drives');
      expect(id, greaterThan(0));

      await db.update(
        DatabaseConstants.collectionsTable,
        {DatabaseConstants.collectionName: 'Mountain Trips'},
        where: '${DatabaseConstants.collectionId} = ?',
        whereArgs: [id],
      );

      var rows = await db.query(DatabaseConstants.collectionsTable);
      expect(Collection.fromMap(rows.first).name, 'Mountain Trips');

      await db.delete(
        DatabaseConstants.collectionsTable,
        where: '${DatabaseConstants.collectionId} = ?',
        whereArgs: [id],
      );

      rows = await db.query(DatabaseConstants.collectionsTable);
      expect(rows, isEmpty);
    });

    test('an empty collection is valid', () async {
      await insertCollection(db, 'Someday');
      expect(await countRows(db, DatabaseConstants.collectionsTable), 1);
      expect(await countRows(db, DatabaseConstants.tripCollectionsTable), 0);
    });

    test('a trip can belong to multiple collections', () async {
      final tripId = await insertTrip(db, vehicleId);
      final a = await insertCollection(db, 'Oman Road Trip');
      final b = await insertCollection(db, 'Favourites 2026');

      await link(db, tripId, a);
      await link(db, tripId, b);

      final rows = await db.query(
        DatabaseConstants.tripCollectionsTable,
        where: '${DatabaseConstants.tripCollectionTripId} = ?',
        whereArgs: [tripId],
      );
      expect(rows, hasLength(2));
    });

    test('a collection can hold multiple trips', () async {
      final collectionId = await insertCollection(db, 'Oman Road Trip');
      for (var i = 0; i < 3; i++) {
        final tripId = await insertTrip(db, vehicleId, name: 'Leg $i');
        await link(db, tripId, collectionId);
      }

      final rows = await db.query(
        DatabaseConstants.tripCollectionsTable,
        where: '${DatabaseConstants.tripCollectionCollectionId} = ?',
        whereArgs: [collectionId],
      );
      expect(rows, hasLength(3));
    });

    test('adding the same trip twice is idempotent', () async {
      final tripId = await insertTrip(db, vehicleId);
      final collectionId = await insertCollection(db, 'Dupes');

      await link(db, tripId, collectionId);
      await link(db, tripId, collectionId);

      expect(await countRows(db, DatabaseConstants.tripCollectionsTable), 1);
    });

    test('deleting a collection keeps its trips', () async {
      final tripId = await insertTrip(db, vehicleId, name: 'Keep me');
      final collectionId = await insertCollection(db, 'Temporary');
      await link(db, tripId, collectionId);

      await db.delete(
        DatabaseConstants.collectionsTable,
        where: '${DatabaseConstants.collectionId} = ?',
        whereArgs: [collectionId],
      );

      // Trip survives; only the membership cascades away.
      expect(await countRows(db, DatabaseConstants.tripsTable), 1);
      expect(await countRows(db, DatabaseConstants.tripCollectionsTable), 0);

      final rows = await db.query(DatabaseConstants.tripsTable);
      expect(Trip.fromMap(rows.first).name, 'Keep me');
    });

    test('deleting a trip removes its collection relationships', () async {
      final tripId = await insertTrip(db, vehicleId);
      final a = await insertCollection(db, 'A');
      final b = await insertCollection(db, 'B');
      await link(db, tripId, a);
      await link(db, tripId, b);

      await db.delete(
        DatabaseConstants.tripsTable,
        where: '${DatabaseConstants.tripId} = ?',
        whereArgs: [tripId],
      );

      expect(await countRows(db, DatabaseConstants.tripCollectionsTable), 0);
      // Both collections themselves remain.
      expect(await countRows(db, DatabaseConstants.collectionsTable), 2);
    });

    test('removing from one collection leaves the others intact', () async {
      final tripId = await insertTrip(db, vehicleId);
      final a = await insertCollection(db, 'A');
      final b = await insertCollection(db, 'B');
      await link(db, tripId, a);
      await link(db, tripId, b);

      await db.delete(
        DatabaseConstants.tripCollectionsTable,
        where:
            '${DatabaseConstants.tripCollectionTripId} = ? AND '
            '${DatabaseConstants.tripCollectionCollectionId} = ?',
        whereArgs: [tripId, a],
      );

      final remaining = await db.query(
        DatabaseConstants.tripCollectionsTable,
        where: '${DatabaseConstants.tripCollectionTripId} = ?',
        whereArgs: [tripId],
      );
      expect(remaining, hasLength(1));
      expect(
        remaining.first[DatabaseConstants.tripCollectionCollectionId],
        b,
      );
    });

    test('trip counts join correctly, including zero', () async {
      final withTrips = await insertCollection(db, 'Busy');
      await insertCollection(db, 'Empty');
      final tripId = await insertTrip(db, vehicleId);
      await link(db, tripId, withTrips);

      final rows = await db.rawQuery('''
        SELECT c.*, COUNT(tc.${DatabaseConstants.tripCollectionTripId}) AS tripCount
        FROM ${DatabaseConstants.collectionsTable} c
        LEFT JOIN ${DatabaseConstants.tripCollectionsTable} tc
          ON tc.${DatabaseConstants.tripCollectionCollectionId} =
             c.${DatabaseConstants.collectionId}
        GROUP BY c.${DatabaseConstants.collectionId}
        ORDER BY c.${DatabaseConstants.collectionName}
      ''');

      final collections = rows.map(Collection.fromMap).toList();
      expect(collections, hasLength(2));
      expect(collections.firstWhere((c) => c.name == 'Busy').tripCount, 1);
      expect(collections.firstWhere((c) => c.name == 'Empty').tripCount, 0);
    });

    test('trips without collections still appear in all trips', () async {
      await insertTrip(db, vehicleId, name: 'Loner');
      final collectionId = await insertCollection(db, 'Group');
      final grouped = await insertTrip(db, vehicleId, name: 'Grouped');
      await link(db, grouped, collectionId);

      expect(await countRows(db, DatabaseConstants.tripsTable), 2);
    });
  });
}
