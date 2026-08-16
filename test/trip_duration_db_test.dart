import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/database/migrations.dart';
import 'package:car_tracker/database/tables/collections_table.dart';
import 'package:car_tracker/database/tables/fuel_tables.dart';
import 'package:car_tracker/database/tables/location_points_table.dart';
import 'package:car_tracker/database/tables/vehicles_table.dart';
import 'package:car_tracker/database/dao/stop_dao.dart';
import 'package:car_tracker/models/recorded_stop.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/legacy_schema.dart';

/// A v6 database: everything the app had before pause accounting.
Future<Database> openV6() {
  return databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: 6,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON;'),
      onCreate: (db, _) async {
        await db.execute(VehiclesTable.createTable);
        await db.execute(tripsTablePreV7);
        await db.execute(LocationPointsTable.createTable);
        await db.execute(CollectionsTable.createTable);
        await db.execute(TripCollectionsTable.createTable);
        await db.execute(FuelEntriesTable.createTable);
        await db.execute(OdometerReadingsTable.createTable);
      },
    ),
  );
}

Future<int> seedTrip(Database db) async {
  final vehicleId = await db.insert(DatabaseConstants.vehiclesTable, {
    DatabaseConstants.vehicleName: 'Camry',
  });

  return db.insert(DatabaseConstants.tripsTable, {
    DatabaseConstants.tripName: 'Old drive',
    DatabaseConstants.tripVehicleId: vehicleId,
    DatabaseConstants.tripStartTime: 1000,
    DatabaseConstants.tripEndTime: 601000,
    DatabaseConstants.tripCreatedAt: 1000,
    DatabaseConstants.tripStartLatitude: 1.0,
    DatabaseConstants.tripStartLongitude: 2.0,
    DatabaseConstants.tripTotalDistance: 5000.0,
    DatabaseConstants.tripTotalDuration: 540.0,
    DatabaseConstants.tripMovingDuration: 500.0,
    DatabaseConstants.tripStopDuration: 40.0,
    DatabaseConstants.tripNotes: 'kept',
    DatabaseConstants.tripIsFavorite: 1,
  });
}

void main() {
  setUpAll(sqfliteFfiInit);

  late Database db;

  group('v7 migration', () {
    setUp(() async {
      db = await openV6();
      await seedTrip(db);
      await DatabaseMigrations.run(db, 6, DatabaseConstants.databaseVersion);
    });

    tearDown(() async => db.close());

    test('adds the paused duration column', () async {
      final columns = await db.rawQuery(
        'PRAGMA table_info(${DatabaseConstants.tripsTable});',
      );

      expect(
        columns.map((c) => c['name']),
        contains(DatabaseConstants.tripPausedDuration),
      );
    });

    test('existing trips keep every value they had', () async {
      final rows = await db.query(DatabaseConstants.tripsTable);
      final trip = Trip.fromMap(rows.single);

      expect(trip.name, 'Old drive');
      expect(trip.totalDistance, 5000.0);
      expect(trip.movingDuration, 500.0);
      expect(trip.notes, 'kept');
      expect(trip.isFavorite, isTrue);
    });

    test('an existing trip has no pause record, rather than a zero', () async {
      final rows = await db.query(DatabaseConstants.tripsTable);

      // Null is the honest value: the app never observed whether this trip
      // was paused, so it must not claim it was recorded straight through.
      expect(rows.single[DatabaseConstants.tripPausedDuration], isNull);
      expect(Trip.fromMap(rows.single).pausedDuration, isNull);
    });

    test('a new trip round-trips its paused duration', () async {
      final rows = await db.query(DatabaseConstants.tripsTable);
      final existing = Trip.fromMap(rows.single);

      final id = await db.insert(
        DatabaseConstants.tripsTable,
        Trip(
          name: 'Paused drive',
          vehicleId: existing.vehicleId,
          startTime: DateTime.fromMillisecondsSinceEpoch(1000),
          endTime: DateTime.fromMillisecondsSinceEpoch(3601000),
          createdAt: DateTime.fromMillisecondsSinceEpoch(1000),
          startLatitude: 1,
          startLongitude: 2,
          pausedDuration: 600.0,
        ).toMap()..remove(DatabaseConstants.tripId),
      );

      final saved = Trip.fromMap(
        (await db.query(
          DatabaseConstants.tripsTable,
          where: '${DatabaseConstants.tripId} = ?',
          whereArgs: [id],
        )).single,
      );

      expect(saved.pausedDuration, 600.0);
    });

    test('re-running from the current version is a no-op', () async {
      // Migrations key off the old version alone, so a database already at the
      // current version must apply nothing.
      await expectLater(
        DatabaseMigrations.run(
          db,
          DatabaseConstants.databaseVersion,
          DatabaseConstants.databaseVersion,
        ),
        completes,
      );
    });
  });

  group('v8 migration', () {
    setUp(() async {
      db = await openV6();
      await seedTrip(db);
      await DatabaseMigrations.run(db, 6, DatabaseConstants.databaseVersion);
    });

    tearDown(() async => db.close());

    test('creates the stops table', () async {
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table';",
      );

      expect(
        tables.map((t) => t['name']),
        contains(DatabaseConstants.stopsTable),
      );
    });

    test('an existing trip has no observation count, rather than zero', () async {
      final rows = await db.query(DatabaseConstants.tripsTable);

      // The app was not counting observations when this trip was recorded, so
      // its retention is unknown, not perfect.
      expect(
        rows.single[DatabaseConstants.tripObservedPointCount],
        isNull,
      );
      expect(Trip.fromMap(rows.single).observedPointCount, isNull);
    });

    test('stops round-trip and read back in order', () async {
      final tripId = Trip.fromMap(
        (await db.query(DatabaseConstants.tripsTable)).single,
      ).id!;

      final dao = StopDao();
      for (final minute in [20, 5, 40]) {
        await db.insert(
          DatabaseConstants.stopsTable,
          RecordedStop(
            tripId: tripId,
            startTime: DateTime.fromMillisecondsSinceEpoch(minute * 60000),
            endTime: DateTime.fromMillisecondsSinceEpoch(
              minute * 60000 + 180000,
            ),
            latitude: 25.1,
            longitude: 55.2,
            horizontalAccuracy: 6,
            averageAccuracy: 9.5,
            sampleCount: 40,
          ).toMap()..remove(DatabaseConstants.stopId),
        );
      }

      final rows = await db.query(
        DatabaseConstants.stopsTable,
        orderBy: '${DatabaseConstants.stopStartTime} ASC',
      );
      final stops = rows.map(RecordedStop.fromMap).toList();

      // Ordered by start time. Compared in epoch terms because
      // DateTime.fromMillisecondsSinceEpoch returns local time.
      expect(
        stops.map((s) => s.startTime.millisecondsSinceEpoch),
        [5 * 60000, 20 * 60000, 40 * 60000],
      );
      expect(stops.first.duration, const Duration(minutes: 3));
      expect(stops.first.horizontalAccuracy, 6);
      expect(stops.first.averageAccuracy, 9.5);
      expect(stops.first.sampleCount, 40);
      expect(dao, isNotNull);
    });

    test('an open stop keeps a null end rather than a fabricated one', () async {
      final tripId = Trip.fromMap(
        (await db.query(DatabaseConstants.tripsTable)).single,
      ).id!;

      await db.insert(
        DatabaseConstants.stopsTable,
        RecordedStop(
          tripId: tripId,
          startTime: DateTime.fromMillisecondsSinceEpoch(1000),
          latitude: 1,
          longitude: 2,
          horizontalAccuracy: 5,
          averageAccuracy: 5,
          sampleCount: 3,
        ).toMap()..remove(DatabaseConstants.stopId),
      );

      final stop = RecordedStop.fromMap(
        (await db.query(DatabaseConstants.stopsTable)).single,
      );

      expect(stop.endTime, isNull);
      expect(stop.isOpen, isTrue);
      expect(stop.duration, Duration.zero);
    });

    test('deleting a trip deletes its stops', () async {
      final tripId = Trip.fromMap(
        (await db.query(DatabaseConstants.tripsTable)).single,
      ).id!;

      await db.insert(
        DatabaseConstants.stopsTable,
        RecordedStop(
          tripId: tripId,
          startTime: DateTime.fromMillisecondsSinceEpoch(1000),
          endTime: DateTime.fromMillisecondsSinceEpoch(200000),
          latitude: 1,
          longitude: 2,
          horizontalAccuracy: 5,
          averageAccuracy: 5,
          sampleCount: 3,
        ).toMap()..remove(DatabaseConstants.stopId),
      );

      expect((await db.query(DatabaseConstants.stopsTable)).length, 1);

      await db.delete(
        DatabaseConstants.tripsTable,
        where: '${DatabaseConstants.tripId} = ?',
        whereArgs: [tripId],
      );

      expect(await db.query(DatabaseConstants.stopsTable), isEmpty);
    });

    test('a stop cannot be attached to a trip that does not exist', () async {
      await expectLater(
        db.insert(
          DatabaseConstants.stopsTable,
          RecordedStop(
            tripId: 999999,
            startTime: DateTime.fromMillisecondsSinceEpoch(1000),
            endTime: DateTime.fromMillisecondsSinceEpoch(2000),
            latitude: 1,
            longitude: 2,
            horizontalAccuracy: 5,
            averageAccuracy: 5,
            sampleCount: 1,
          ).toMap()..remove(DatabaseConstants.stopId),
        ),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('deleting one trip leaves another trip\'s stops alone', () async {
      final existing = Trip.fromMap(
        (await db.query(DatabaseConstants.tripsTable)).single,
      );

      final otherTripId = await db.insert(
        DatabaseConstants.tripsTable,
        Trip(
          name: 'Second drive',
          vehicleId: existing.vehicleId,
          startTime: DateTime.fromMillisecondsSinceEpoch(1000),
          endTime: DateTime.fromMillisecondsSinceEpoch(2000),
          createdAt: DateTime.fromMillisecondsSinceEpoch(1000),
          startLatitude: 1,
          startLongitude: 2,
        ).toMap()..remove(DatabaseConstants.tripId),
      );

      for (final tripId in [existing.id!, otherTripId]) {
        await db.insert(
          DatabaseConstants.stopsTable,
          RecordedStop(
            tripId: tripId,
            startTime: DateTime.fromMillisecondsSinceEpoch(1000),
            endTime: DateTime.fromMillisecondsSinceEpoch(200000),
            latitude: 1,
            longitude: 2,
            horizontalAccuracy: 5,
            averageAccuracy: 5,
            sampleCount: 3,
          ).toMap()..remove(DatabaseConstants.stopId),
        );
      }

      await db.delete(
        DatabaseConstants.tripsTable,
        where: '${DatabaseConstants.tripId} = ?',
        whereArgs: [existing.id],
      );

      final remaining = (await db.query(DatabaseConstants.stopsTable))
          .map(RecordedStop.fromMap)
          .toList();

      expect(remaining, hasLength(1));
      expect(remaining.single.tripId, otherTripId);
    });
  });
}
