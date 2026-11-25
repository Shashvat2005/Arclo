import 'package:car_tracker/core/navigation/trip_type.dart';
import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/database/migrations.dart';
import 'package:car_tracker/database/tables/collections_table.dart';
import 'package:car_tracker/database/tables/location_points_table.dart';
import 'package:car_tracker/database/tables/stops_table.dart';
import 'package:car_tracker/database/tables/trips_table.dart';
import 'package:car_tracker/database/tables/vehicles_table.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/legacy_schema.dart';

/// A v11 database: everything except the navigation columns.
Future<Database> openV11() {
  return databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: 11,
      singleInstance: false,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON;'),
      onCreate: (db, _) async {
        await db.execute(VehiclesTable.createTable);
        // The v9-era Trips table, then the migrations that follow it. Building
        // today's table and migrating on top would add columns twice.
        await db.execute(tripsTablePreV9);
        await db.execute(LocationPointsTable.createTable);
        await db.execute(CollectionsTable.createTable);
        await db.execute(TripCollectionsTable.createTable);
        await db.execute(StopsTable.createTable);
        await DatabaseMigrations.run(db, 8, 11);
      },
    ),
  );
}

Future<int> insertVehicle(Database db) => db.insert(
  DatabaseConstants.vehiclesTable,
  {DatabaseConstants.vehicleName: 'Camry'},
);

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('the v12 migration', () {
    test(
      'existing trips stay tracked, and stay exactly as they were',
      () async {
        final db = await openV11();
        addTearDown(db.close);

        final vehicleId = await insertVehicle(db);
        await db.insert(DatabaseConstants.tripsTable, {
          DatabaseConstants.tripName: 'Commute',
          DatabaseConstants.tripVehicleId: vehicleId,
          DatabaseConstants.tripCreatedAt: 1000,
          DatabaseConstants.tripStartLatitude: 28.6,
          DatabaseConstants.tripStartLongitude: 77.2,
          DatabaseConstants.tripTotalDistance: 18400.0,
          DatabaseConstants.tripTotalDuration: 1920.0,
          DatabaseConstants.tripMaxSpeed: 24.0,
          DatabaseConstants.tripTravelMode: 'car',
        });

        final before = (await db.query(DatabaseConstants.tripsTable)).first;

        await DatabaseMigrations.run(db, 11, DatabaseConstants.databaseVersion);

        final after = (await db.query(DatabaseConstants.tripsTable)).first;

        // Purely additive. No statistic is touched: distance, duration and
        // speeds were measured from GPS and have nothing to do with any plan.
        for (final key in before.keys) {
          expect(after[key], before[key], reason: key);
        }

        // A statement of fact rather than a guess: navigation did not exist
        // before v12, so every existing trip was a tracked one.
        expect(after[DatabaseConstants.tripType], 'tracking');
        expect(after[DatabaseConstants.tripDestinationLatitude], isNull);
        expect(after[DatabaseConstants.tripPlannedDistance], isNull);
        expect(after[DatabaseConstants.tripRerouteCount], isNull);

        final trip = Trip.fromMap(after);
        expect(trip.type, TripType.tracking);
        expect(trip.isNavigation, isFalse);
        expect(trip.hasPlannedRoute, isFalse);
        expect(after[DatabaseConstants.tripTravelMode], 'car');
      },
    );

    test('a navigation trip round-trips with its metadata', () async {
      final db = await openV11();
      addTearDown(db.close);
      await DatabaseMigrations.run(db, 11, DatabaseConstants.databaseVersion);

      final vehicleId = await insertVehicle(db);

      final stored = Trip(
        name: 'Airport run',
        vehicleId: vehicleId,
        createdAt: DateTime.fromMillisecondsSinceEpoch(2000),
        startLatitude: 28.6139,
        startLongitude: 77.2090,
        totalDistance: 19100,
        totalDuration: 2040,
        type: TripType.navigation,
        destinationLatitude: 28.5562,
        destinationLongitude: 77.1000,
        destinationName: 'Delhi Airport',
        plannedDistance: 18400,
        plannedDuration: 1920,
        finalPlannedDistance: 18900,
        finalPlannedDuration: 1980,
        rerouteCount: 2,
      );

      final id = await db.insert(
        DatabaseConstants.tripsTable,
        stored.toMap()..remove(DatabaseConstants.tripId),
      );

      final row = (await db.query(
        DatabaseConstants.tripsTable,
        where: '${DatabaseConstants.tripId} = ?',
        whereArgs: [id],
      )).first;

      final trip = Trip.fromMap(row);

      expect(trip.type, TripType.navigation);
      expect(trip.isNavigation, isTrue);
      expect(trip.destinationName, 'Delhi Airport');
      expect(trip.destination, isA<LatLng>());
      expect(trip.destination!.latitude, closeTo(28.5562, 0.0001));
      expect(trip.rerouteCount, 2);

      // Planned and actual are separate facts, and stay separate.
      expect(trip.plannedDistance, 18400);
      expect(trip.finalPlannedDistance, 18900);
      expect(trip.totalDistance, 19100);
    });

    test('fresh installs and upgrades agree about the schema', () async {
      final fresh = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: DatabaseConstants.databaseVersion,
          singleInstance: false,
          onCreate: (db, _) async {
            await db.execute(VehiclesTable.createTable);
            await db.execute(TripsTable.createTable);
          },
        ),
      );
      addTearDown(fresh.close);

      final upgraded = await openV11();
      addTearDown(upgraded.close);
      await DatabaseMigrations.run(
        upgraded,
        11,
        DatabaseConstants.databaseVersion,
      );

      Future<Object?> shapeOf(Database db) async => (await db.rawQuery(
        'PRAGMA table_info(${DatabaseConstants.tripsTable})',
      )).map((c) => '${c['name']}:${c['type']}').toList();

      // A new phone and an old phone must not disagree about what the app can
      // store.
      expect(await shapeOf(fresh), await shapeOf(upgraded));
    });

    test('no routing response is stored anywhere', () async {
      final db = await openV11();
      addTearDown(db.close);
      await DatabaseMigrations.run(db, 11, DatabaseConstants.databaseVersion);

      final columns = await db.rawQuery(
        'PRAGMA table_info(${DatabaseConstants.tripsTable})',
      );
      final names = columns.map((c) => c['name'].toString()).toList();

      // Coordinates, a name and four numbers. Never the routing JSON, and
      // never the planned geometry — the recorded track already says where
      // the vehicle went.
      expect(names, isNot(contains('routeJson')));
      expect(names, isNot(contains('plannedGeometry')));
      expect(names, isNot(contains('routeResponse')));
      expect(columns.map((c) => c['type']), isNot(contains('BLOB')));
    });
  });
}
