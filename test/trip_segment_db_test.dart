import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/database/migrations.dart';
import 'package:car_tracker/database/tables/collections_table.dart';
import 'package:car_tracker/database/tables/location_points_table.dart';
import 'package:car_tracker/database/tables/stops_table.dart';
import 'package:car_tracker/database/tables/trips_table.dart';
import 'package:car_tracker/database/tables/trip_segments_table.dart';
import 'package:car_tracker/database/tables/vehicles_table.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/trip_segment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/legacy_schema.dart';

/// A v12 database: everything except the segments table.
///
/// v13 alters no existing table, so Trips is built from the live definition —
/// see the note in `support/legacy_schema.dart`.
Future<Database> openV12() {
  return databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: 12,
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

/// A v8 database, four versions back, to prove the whole ladder still climbs.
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
        await db.execute(TripSegmentsTable.createTable);
        await DatabaseMigrations.createTripSegmentIndexes(db);
      },
    ),
  );
}

Future<int> addVehicle(Database db) => db.insert(
  DatabaseConstants.vehiclesTable,
  {DatabaseConstants.vehicleName: 'Camry'},
);

Future<int> addTrip(
  Database db,
  int vehicleId, {
  String? travelMode = 'car',
  int? endTime = 9000,
}) {
  return db.insert(DatabaseConstants.tripsTable, {
    DatabaseConstants.tripName: 'Commute',
    DatabaseConstants.tripVehicleId: vehicleId,
    DatabaseConstants.tripCreatedAt: 1000,
    DatabaseConstants.tripStartTime: 1000,
    DatabaseConstants.tripEndTime: endTime,
    DatabaseConstants.tripStartLatitude: 12.9,
    DatabaseConstants.tripStartLongitude: 77.5,
    DatabaseConstants.tripTotalDistance: 42000.0,
    DatabaseConstants.tripTravelMode: travelMode,
  });
}

Future<int> addSegment(
  Database db,
  int tripId, {
  String mode = 'walking',
  int start = 1000,
  int? end,
}) {
  return db.insert(DatabaseConstants.tripSegmentsTable, {
    DatabaseConstants.tripSegmentTripId: tripId,
    DatabaseConstants.tripSegmentTravelMode: mode,
    DatabaseConstants.tripSegmentStartTime: start,
    DatabaseConstants.tripSegmentEndTime: end,
  });
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  // ----------------------------------------------------------- the migration

  group('the v13 migration', () {
    late Database db;

    setUp(() async => db = await openV12());
    tearDown(() async => db.close());

    test('adds the table without disturbing existing trips', () async {
      final vehicleId = await addVehicle(db);
      final tripId = await addTrip(db, vehicleId);

      await DatabaseMigrations.run(db, 12, 13);

      final rows = await db.query(DatabaseConstants.tripsTable);
      expect(rows, hasLength(1));
      expect(rows.first[DatabaseConstants.tripId], tripId);
      expect(rows.first[DatabaseConstants.tripTotalDistance], 42000.0);
      expect(rows.first[DatabaseConstants.tripTravelMode], 'car');
    });

    test('creates no segments for trips that predate it', () async {
      final vehicleId = await addVehicle(db);
      await addTrip(db, vehicleId);
      await addTrip(db, vehicleId, travelMode: null);

      await DatabaseMigrations.run(db, 12, 13);

      // Deliberately nothing. Backfilling would mean asserting a mode was
      // chosen for the second trip, whose column is null precisely because no
      // choice was ever made, and inventing boundaries for both.
      final segments = await db.query(DatabaseConstants.tripSegmentsTable);
      expect(segments, isEmpty);
    });

    test('the old column is left exactly as it was', () async {
      final vehicleId = await addVehicle(db);
      await addTrip(db, vehicleId, travelMode: null);

      await DatabaseMigrations.run(db, 12, 13);

      final rows = await db.query(DatabaseConstants.tripsTable);
      expect(rows.first[DatabaseConstants.tripTravelMode], isNull);
    });

    test('the migrated schema stores segments on new trips', () async {
      await DatabaseMigrations.run(db, 12, 13);

      final vehicleId = await addVehicle(db);
      final tripId = await addTrip(db, vehicleId);
      await addSegment(db, tripId, mode: 'train', start: 2000, end: 3000);

      final rows = await db.query(DatabaseConstants.tripSegmentsTable);
      expect(rows, hasLength(1));
      expect(rows.first[DatabaseConstants.tripSegmentTravelMode], 'train');
    });
  });

  group('an install several versions behind', () {
    test('climbs the whole ladder and arrives with the table', () async {
      final db = await openV8();
      addTearDown(db.close);

      final vehicleId = await addVehicle(db);
      await db.insert(DatabaseConstants.tripsTable, {
        DatabaseConstants.tripName: 'Old',
        DatabaseConstants.tripVehicleId: vehicleId,
        DatabaseConstants.tripCreatedAt: 1,
        DatabaseConstants.tripStartLatitude: 0.0,
        DatabaseConstants.tripStartLongitude: 0.0,
      });

      await DatabaseMigrations.run(db, 8, DatabaseConstants.databaseVersion);

      final tripId = (await db.query(
        DatabaseConstants.tripsTable,
      )).first[DatabaseConstants.tripId] as int;

      await addSegment(db, tripId, mode: 'cycling');
      expect(await db.query(DatabaseConstants.tripSegmentsTable), hasLength(1));
    });
  });

  group('a fresh installation', () {
    test('has the table and both indexes from the start', () async {
      final db = await openCurrent();
      addTearDown(db.close);

      final indexes = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'index' "
        "AND tbl_name = '${DatabaseConstants.tripSegmentsTable}'",
      );
      final names = indexes.map((row) => row['name']).toSet();

      expect(names, contains('idx_trip_segment_trip'));
      expect(names, contains('idx_trip_segment_open'));
    });
  });

  // ------------------------------------------------------------- invariants

  group('the database enforces one open segment per trip', () {
    late Database db;
    late int tripId;

    setUp(() async {
      db = await openCurrent();
      final vehicleId = await addVehicle(db);
      tripId = await addTrip(db, vehicleId, endTime: null);
    });
    tearDown(() async => db.close());

    test('a second open segment is refused', () async {
      await addSegment(db, tripId, mode: 'walking');

      // Not a convention the service is trusted to keep: recovery, resuming
      // and every mode change depend on there being exactly one, so it is a
      // partial unique index that cannot be forgotten.
      await expectLater(
        addSegment(db, tripId, mode: 'train', start: 2000),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('but any number of closed ones are fine', () async {
      await addSegment(db, tripId, mode: 'walking', start: 1000, end: 2000);
      await addSegment(db, tripId, mode: 'train', start: 2000, end: 3000);
      await addSegment(db, tripId, mode: 'car', start: 3000, end: 4000);
      await addSegment(db, tripId, mode: 'walking', start: 4000);

      expect(await db.query(DatabaseConstants.tripSegmentsTable), hasLength(4));
    });

    test('and two trips may each have one open', () async {
      final otherTrip = await addTrip(
        db,
        (await db.query(DatabaseConstants.vehiclesTable))
                .first[DatabaseConstants.vehicleId]
            as int,
        endTime: null,
      );

      await addSegment(db, tripId, mode: 'walking');
      await addSegment(db, otherTrip, mode: 'train');

      expect(await db.query(DatabaseConstants.tripSegmentsTable), hasLength(2));
    });

    test('deleting the trip takes its segments with it', () async {
      await addSegment(db, tripId, mode: 'walking', start: 1000, end: 2000);
      await addSegment(db, tripId, mode: 'train', start: 2000);

      await db.delete(
        DatabaseConstants.tripsTable,
        where: '${DatabaseConstants.tripId} = ?',
        whereArgs: [tripId],
      );

      // Through ON DELETE CASCADE, so no deletion path has to remember.
      expect(await db.query(DatabaseConstants.tripSegmentsTable), isEmpty);
    });
  });

  // ----------------------------------------------------------- legacy trips

  group('a trip recorded before segments existed', () {
    test('resolves to the single segment it implicitly had', () {
      final trip = Trip(
        id: 7,
        name: 'Commute',
        vehicleId: 1,
        createdAt: DateTime.utc(2026, 1, 1),
        startTime: DateTime.utc(2026, 1, 1, 8),
        endTime: DateTime.utc(2026, 1, 1, 9),
        startLatitude: 12.9,
        startLongitude: 77.5,
        travelMode: TravelMode.cycling,
      );

      final resolved = trip.resolvedSegments(const []);

      expect(resolved, hasLength(1));
      expect(resolved.single.travelMode, TravelMode.cycling);
      expect(resolved.single.startTime, trip.startTime);
      expect(resolved.single.endTime, trip.endTime);
    });

    test('one recorded before travel modes at all resolves to a drive', () {
      final trip = Trip(
        id: 7,
        name: 'Commute',
        vehicleId: 1,
        createdAt: DateTime.utc(2026, 1, 1),
        startTime: DateTime.utc(2026, 1, 1, 8),
        endTime: DateTime.utc(2026, 1, 1, 9),
        startLatitude: 0,
        startLongitude: 0,
      );

      expect(trip.resolvedSegments(const []).single.travelMode, TravelMode.car);
    });

    test('and one boundary is never invented from a route', () {
      final trip = Trip(
        id: 7,
        name: 'Commute',
        vehicleId: 1,
        createdAt: DateTime.utc(2026, 1, 1),
        startTime: DateTime.utc(2026, 1, 1, 8),
        endTime: DateTime.utc(2026, 1, 1, 9),
        startLatitude: 0,
        startLongitude: 0,
        travelMode: TravelMode.car,
      );

      // One segment spanning the trip is the *absence* of segmentation, not a
      // guess at one. A journey that really was a walk then a train must never
      // be split here on speed or geometry — only the user creates boundaries.
      expect(trip.resolvedSegments(const []), hasLength(1));
    });

    test('stored segments always win over the legacy column', () {
      final trip = Trip(
        id: 7,
        name: 'Commute',
        vehicleId: 1,
        createdAt: DateTime.utc(2026, 1, 1),
        startTime: DateTime.utc(2026, 1, 1, 8),
        startLatitude: 0,
        startLongitude: 0,
        travelMode: TravelMode.walking,
      );

      final stored = [
        TripSegment(
          tripId: 7,
          travelMode: TravelMode.walking,
          startTime: DateTime.utc(2026, 1, 1, 8),
          endTime: DateTime.utc(2026, 1, 1, 8, 22),
        ),
        TripSegment(
          tripId: 7,
          travelMode: TravelMode.train,
          startTime: DateTime.utc(2026, 1, 1, 8, 22),
        ),
      ];

      expect(trip.resolvedSegments(stored), stored);
    });

    test('an interrupted legacy trip resolves to nothing rather than a guess',
        () {
      final trip = Trip(
        id: 7,
        name: '',
        vehicleId: 1,
        createdAt: DateTime.utc(2026, 1, 1),
        startLatitude: 0,
        startLongitude: 0,
        travelMode: TravelMode.car,
      );

      // No start time to build one from, and inventing one would be claiming
      // the journey began when the row was written.
      expect(trip.resolvedSegments(const []), isEmpty);
    });
  });

  // ------------------------------------------------------------ round trips

  group('the model round-trips', () {
    test('every mode survives the database', () async {
      final db = await openCurrent();
      addTearDown(db.close);

      final vehicleId = await addVehicle(db);
      final tripId = await addTrip(db, vehicleId);

      for (final mode in TravelMode.values) {
        final segment = TripSegment(
          tripId: tripId,
          travelMode: mode,
          startTime: DateTime.fromMillisecondsSinceEpoch(mode.index * 1000),
          endTime: DateTime.fromMillisecondsSinceEpoch(
            mode.index * 1000 + 500,
          ),
        );
        await db.insert(
          DatabaseConstants.tripSegmentsTable,
          segment.toMap()..remove(DatabaseConstants.tripSegmentId),
        );
      }

      final rows = await db.query(
        DatabaseConstants.tripSegmentsTable,
        orderBy: '${DatabaseConstants.tripSegmentStartTime} ASC',
      );
      final read = rows.map(TripSegment.fromMap).toList();

      expect(read.map((s) => s.travelMode), TravelMode.values);
      expect(read.every((s) => s.endTime != null), isTrue);
    });

    test('a mode this build does not recognise reads as the default', () async {
      final db = await openCurrent();
      addTearDown(db.close);

      final vehicleId = await addVehicle(db);
      final tripId = await addTrip(db, vehicleId);
      await addSegment(db, tripId, mode: 'hovercraft', start: 1, end: 2);

      // A row written by a newer build must not make this one unable to read
      // its own database.
      final rows = await db.query(DatabaseConstants.tripSegmentsTable);
      expect(TripSegment.fromMap(rows.first).travelMode, TravelMode.car);
    });

    test('a segment cannot end before it began', () {
      final segment = TripSegment(
        tripId: 1,
        travelMode: TravelMode.train,
        startTime: DateTime.utc(2026, 1, 1, 8, 30),
      );

      // GPS timestamps and the device clock can disagree by a second or two,
      // and a negative duration would follow every figure derived from it.
      final closed = segment.closedAt(DateTime.utc(2026, 1, 1, 8, 29));

      expect(closed.endTime, segment.startTime);
      expect(closed.duration, Duration.zero);
    });
  });
}
