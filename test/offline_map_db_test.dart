import 'package:car_tracker/core/offline/geo_bounds.dart';
import 'package:car_tracker/core/offline/offline_map_format.dart';
import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:car_tracker/core/offline/vector/vector_schema.dart';
import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/database/migrations.dart';
import 'package:car_tracker/database/tables/collections_table.dart';
import 'package:car_tracker/database/tables/location_points_table.dart';
import 'package:car_tracker/database/tables/offline_maps_table.dart';
import 'package:car_tracker/database/tables/stops_table.dart';

import 'support/legacy_schema.dart';
import 'package:car_tracker/database/tables/vehicles_table.dart';
import 'package:car_tracker/models/offline_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A v9 database: everything except the offline map registry.
Future<Database> openV9() {
  return databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: 9,
      // Its own in-memory database, so a test can hold two at once and
      // compare their schemas.
      singleInstance: false,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON;'),
      onCreate: (db, _) async {
        await db.execute(VehiclesTable.createTable);
        // The v9-era Trips table, not today's. `TripsTable.createTable` is the
        // current shape and grows with the app; building it here and then
        // running migrations would try to add columns that are already there.
        await db.execute(tripsTablePreV9);
        await db.execute('''
          ALTER TABLE ${DatabaseConstants.tripsTable}
          ADD COLUMN ${DatabaseConstants.tripTravelMode} TEXT;
        ''');
        await db.execute(LocationPointsTable.createTable);
        await db.execute(CollectionsTable.createTable);
        await db.execute(TripCollectionsTable.createTable);
        await db.execute(StopsTable.createTable);
      },
    ),
  );
}

OfflineMap sample({
  String name = 'Dubai',
  String path = '/maps/dubai.mbtiles',
}) {
  return OfflineMap(
    name: name,
    format: OfflineMapFormat.mbtiles,
    origin: OfflineMapOrigin.imported,
    path: path,
    sizeBytes: 842 * 1024 * 1024,
    createdAt: DateTime(2026, 8, 21),
    bounds: const GeoBounds(west: 55, south: 24.8, east: 55.6, north: 25.4),
    minZoom: 8,
    maxZoom: 17,
    tileFormat: 'png',
  );
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('the v10 migration', () {
    late Database db;

    setUp(() async => db = await openV9());
    tearDown(() async => db.close());

    test('adds the registry without touching anything else', () async {
      final vehicleId = await db.insert(DatabaseConstants.vehiclesTable, {
        DatabaseConstants.vehicleName: 'Camry',
      });
      await db.insert(DatabaseConstants.tripsTable, {
        DatabaseConstants.tripName: 'Commute',
        DatabaseConstants.tripVehicleId: vehicleId,
        DatabaseConstants.tripCreatedAt: 1000,
        DatabaseConstants.tripStartLatitude: 25.2,
        DatabaseConstants.tripStartLongitude: 55.3,
        DatabaseConstants.tripTotalDistance: 42000.0,
      });

      final before = (await db.query(DatabaseConstants.tripsTable)).first;
      await DatabaseMigrations.run(db, 9, DatabaseConstants.databaseVersion);
      final after = (await db.query(DatabaseConstants.tripsTable)).first;

      // Purely additive: an install with no offline maps must be
      // indistinguishable from one that never upgraded.
      for (final key in before.keys) {
        expect(after[key], before[key], reason: key);
      }
    });

    test('starts empty', () async {
      await DatabaseMigrations.run(db, 9, DatabaseConstants.databaseVersion);

      final rows = await db.query(DatabaseConstants.offlineMapsTable);
      expect(rows, isEmpty);
    });

    test('the migrated schema round-trips a map', () async {
      await DatabaseMigrations.run(db, 9, DatabaseConstants.databaseVersion);

      await db.insert(
        DatabaseConstants.offlineMapsTable,
        sample().toMap()..remove(DatabaseConstants.offlineMapId),
      );

      final stored = OfflineMap.fromMap(
        (await db.query(DatabaseConstants.offlineMapsTable)).first,
      );

      expect(stored.name, 'Dubai');
      expect(stored.format, OfflineMapFormat.mbtiles);
      expect(stored.origin, OfflineMapOrigin.imported);
      expect(stored.minZoom, 8);
      expect(stored.maxZoom, 17);
      expect(stored.tileFormat, 'png');
      expect(stored.status, OfflineMapStatus.ready);
      expect(stored.bounds!.west, 55);
      expect(stored.sizeLabel, '842 MB');
    });

    test('the same archive cannot be registered twice', () async {
      await DatabaseMigrations.run(db, 9, DatabaseConstants.databaseVersion);

      Future<void> add() => db.insert(
        DatabaseConstants.offlineMapsTable,
        sample().toMap()..remove(DatabaseConstants.offlineMapId),
      );

      await add();
      // Two rows pointing at one file would double the reported storage and
      // delete each other's archive.
      await expectLater(add(), throwsA(isA<DatabaseException>()));
    });

    test('no archive bytes are stored, only a reference', () async {
      await DatabaseMigrations.run(db, 9, DatabaseConstants.databaseVersion);

      final columns = await db.rawQuery(
        'PRAGMA table_info(${DatabaseConstants.offlineMapsTable})',
      );
      final types = {
        for (final column in columns) column['name']: column['type'],
      };

      // A BLOB column here would be an invitation to put a 2 GB map inside
      // SQLite.
      expect(types.values, isNot(contains('BLOB')));
      expect(types[DatabaseConstants.offlineMapPath], 'TEXT');
    });
  });

  group('the v11 migration', () {
    /// A v10 database: the registry as it was before vector archives.
    Future<Database> openV10() async {
      final db = await openV9();
      await DatabaseMigrations.run(db, 9, 10);
      return db;
    }

    test('existing maps stay raster, and stay exactly as they were', () async {
      final db = await openV10();
      addTearDown(db.close);

      await db.insert(DatabaseConstants.offlineMapsTable, {
        DatabaseConstants.offlineMapName: 'Dubai',
        DatabaseConstants.offlineMapFormat: 'mbtiles',
        DatabaseConstants.offlineMapOrigin: 'imported',
        DatabaseConstants.offlineMapPath: '/maps/dubai.mbtiles',
        DatabaseConstants.offlineMapSizeBytes: 4096,
        DatabaseConstants.offlineMapCreatedAt: 1000,
        DatabaseConstants.offlineMapStatus: 'ready',
      });

      final before = (await db.query(DatabaseConstants.offlineMapsTable)).first;

      await DatabaseMigrations.run(db, 10, DatabaseConstants.databaseVersion);

      final row = (await db.query(DatabaseConstants.offlineMapsTable)).first;

      for (final key in before.keys) {
        expect(row[key], before[key], reason: key);
      }

      // A statement of fact rather than a guess: before v11 a vector archive
      // could not be imported at all, so every existing row is raster.
      expect(row[DatabaseConstants.offlineMapContent], 'raster');
      expect(row[DatabaseConstants.offlineMapSchema], isNull);
      expect(row[DatabaseConstants.offlineMapStyleId], isNull);

      expect(OfflineMap.fromMap(row).isVector, isFalse);
    });

    test('a vector map round-trips with its schema and style', () async {
      final db = await openV10();
      addTearDown(db.close);
      await DatabaseMigrations.run(db, 10, DatabaseConstants.databaseVersion);

      final stored = OfflineMap(
        name: 'Oman Vector',
        format: OfflineMapFormat.pmtiles,
        origin: OfflineMapOrigin.imported,
        path: '/maps/oman.pmtiles',
        sizeBytes: 8192,
        createdAt: DateTime.fromMillisecondsSinceEpoch(2000),
        content: TileContent.vector,
        schema: VectorSchema.protomaps,
        styleId: 'protomaps-dark',
      );

      final id = await db.insert(
        DatabaseConstants.offlineMapsTable,
        stored.toMap()..remove(DatabaseConstants.offlineMapId),
      );

      final row = (await db.query(
        DatabaseConstants.offlineMapsTable,
        where: '${DatabaseConstants.offlineMapId} = ?',
        whereArgs: [id],
      )).first;

      final read = OfflineMap.fromMap(row);
      expect(read.isVector, isTrue);
      expect(read.schema, VectorSchema.protomaps);
      expect(read.style!.id, 'protomaps-dark');
      expect(read.needsStyle, isFalse);
    });

    test('still no archive bytes anywhere in the table', () async {
      final db = await openV10();
      addTearDown(db.close);
      await DatabaseMigrations.run(db, 10, DatabaseConstants.databaseVersion);

      final columns = await db.rawQuery(
        'PRAGMA table_info(${DatabaseConstants.offlineMapsTable})',
      );

      // The rule the whole design rests on: a multi-gigabyte archive is a
      // file, and this table holds a path to it. A style document is a few
      // kilobytes of text and is not the same thing.
      expect(columns.map((c) => c['type']), isNot(contains('BLOB')));
    });
  });

  group('a fresh installation', () {
    test('creates the registry with the same shape as the migration', () async {
      // Fresh installs run the table definitions directly and upgrades run
      // the migration; both have to end up with the same schema, or a new
      // phone and an old phone disagree about what the app can store.
      final fresh = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: DatabaseConstants.databaseVersion,
          singleInstance: false,
          onCreate: (db, _) async {
            await db.execute(OfflineMapsTable.createTable);
            await DatabaseMigrations.createOfflineMapIndexes(db);
          },
        ),
      );
      addTearDown(fresh.close);

      final upgraded = await openV9();
      addTearDown(upgraded.close);
      await DatabaseMigrations.run(
        upgraded,
        9,
        DatabaseConstants.databaseVersion,
      );

      Future<Object?> shapeOf(Database db) async => (await db.rawQuery(
        'PRAGMA table_info(${DatabaseConstants.offlineMapsTable})',
      )).map((c) => '${c['name']}:${c['type']}').toList();

      expect(await shapeOf(fresh), await shapeOf(upgraded));
      expect(await fresh.query(DatabaseConstants.offlineMapsTable), isEmpty);
    });
  });

  group('the model', () {
    test('sizes read the way a person would say them', () {
      expect(OfflineMap.formatBytes(0), '0 MB');
      expect(OfflineMap.formatBytes(842 * 1024 * 1024), '842 MB');
      expect(OfflineMap.formatBytes(1932735283), '1.8 GB');
    });

    test('a status carries an explanation the UI can show', () {
      expect(OfflineMapStatus.ready.isUsable, isTrue);
      for (final status in OfflineMapStatus.values) {
        if (status == OfflineMapStatus.ready) continue;
        expect(status.isUsable, isFalse, reason: status.name);
        expect(status.message, isNotEmpty, reason: status.name);
      }
    });

    test('bounds parse and round-trip through storage', () {
      const bounds = GeoBounds(west: 55, south: 24.8, east: 55.6, north: 25.4);
      expect(GeoBounds.tryParse(bounds.storageValue), bounds);
    });

    test('malformed bounds are unknown coverage, not a guess', () {
      expect(GeoBounds.tryParse(null), isNull);
      expect(GeoBounds.tryParse(''), isNull);
      expect(GeoBounds.tryParse('55,24'), isNull);
      expect(GeoBounds.tryParse('a,b,c,d'), isNull);
    });

    test('inverted bounds are corrected rather than refused', () {
      final bounds = GeoBounds.tryParse('55.6,25.4,55.0,24.8')!;
      expect(bounds.west, 55.0);
      expect(bounds.north, 25.4);
      expect(bounds.isValid, isTrue);
    });
  });
}
