import 'package:sqflite/sqflite.dart';

import 'database_constants.dart';
import 'tables/app_settings_table.dart';
import 'tables/collections_table.dart';
import 'tables/fuel_tables.dart';
import 'tables/location_points_table.dart';
import 'tables/offline_maps_table.dart';
import 'tables/stops_table.dart';
import 'tables/trip_segments_table.dart';
import 'tables/trips_table.dart';
import 'tables/saved_places_tables.dart';

class DatabaseMigrations {
  DatabaseMigrations._();

  /// Brings [db] from [oldVersion] up to [newVersion].
  ///
  /// Both bounds are honoured. sqflite always passes the current version, so
  /// in production the upper bound never bites — but a migration test that
  /// wants a database as it stood at v10 has no other way to ask for one, and
  /// a `run(db, 9, 10)` that silently applied v11 as well would make every
  /// such test a test of the wrong thing.
  static Future<void> run(Database db, int oldVersion, int newVersion) async {
    Future<void> step(
      int version,
      Future<void> Function(Database) apply,
    ) async {
      if (oldVersion < version && newVersion >= version) await apply(db);
    }

    await step(2, _migrationV2);
    await step(3, _migrationV3);
    await step(4, _migrationV4);
    await step(5, _migrationV5);
    await step(6, _migrationV6);
    await step(7, _migrationV7);
    await step(8, _migrationV8);
    await step(9, _migrationV9);
    await step(10, _migrationV10);
    await step(11, _migrationV11);
    await step(12, _migrationV12);
    await step(13, _migrationV13);
    await step(14, _migrationV14);
    await step(15, _migrationV15);
    await step(16, SavedPlacesTables.create);
  }

  static Future<void> _migrationV15(Database db) async {
    // Rebuild the tables within SQLite's upgrade transaction. Removing the
    // dependents before Trips avoids triggering foreign-key cascades.
    const trips = DatabaseConstants.tripsTable;
    final tables = {
      trips: TripsTable.createTable,
      DatabaseConstants.locationPointsTable: LocationPointsTable.createTable,
      DatabaseConstants.stopsTable: StopsTable.createTable,
      DatabaseConstants.tripSegmentsTable: TripSegmentsTable.createTable,
      DatabaseConstants.tripCollectionsTable: TripCollectionsTable.createTable,
    };
    const backup = '_arclo_v15_';
    final existing = (await db.query(
      'sqlite_master',
      columns: ['name'],
      where: "type = 'table'",
    )).map((row) => row['name']).toSet();
    await db.execute(
      'CREATE TEMP TABLE ${backup}sequences AS SELECT * FROM sqlite_sequence',
    );
    for (final table in tables.keys.toList().reversed) {
      if (!existing.contains(table)) continue;
      await db.execute(
        'CREATE TEMP TABLE $backup$table AS SELECT * FROM $table',
      );
      await db.execute('DROP TABLE $table');
    }
    for (final entry in tables.entries) {
      final table = entry.key;
      await db.execute(entry.value);
      if (!existing.contains(table)) continue;
      final columns = (await db.rawQuery(
        'PRAGMA table_info($backup$table)',
      )).map((column) => '"${column['name']}"').join(', ');
      await db.execute(
        'INSERT INTO $table ($columns) SELECT $columns FROM $backup$table',
      );
      await db.execute(
        'UPDATE sqlite_sequence SET seq = MAX(seq, COALESCE('
        '(SELECT seq FROM ${backup}sequences WHERE name = ?), 0)) WHERE name = ?',
        [table, table],
      );
      await db.execute(
        'INSERT INTO sqlite_sequence (name, seq) '
        'SELECT name, seq FROM ${backup}sequences WHERE name = ? '
        'AND NOT EXISTS (SELECT 1 FROM sqlite_sequence WHERE name = ?)',
        [table, table],
      );
      await db.execute('DROP TABLE $backup$table');
    }
    await db.execute('DROP TABLE ${backup}sequences');
    await db.execute('''
      UPDATE ${DatabaseConstants.tripSegmentsTable}
      SET ${DatabaseConstants.tripSegmentVehicleId} = (
        SELECT ${DatabaseConstants.tripVehicleId} FROM $trips
        WHERE ${DatabaseConstants.tripId} = ${DatabaseConstants.tripSegmentTripId}
      )
      WHERE ${DatabaseConstants.tripSegmentTravelMode} = 'car'
        AND ${DatabaseConstants.tripSegmentVehicleId} IS NULL
    ''');
    await createTripIndexes(db);
    await createStopIndexes(db);
    await createCollectionIndexes(db);
    await createTripSegmentIndexes(db);
  }

  static Future<void> createTripIndexes(Database db) async {
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_trip_vehicle
      ON ${DatabaseConstants.tripsTable} (${DatabaseConstants.tripVehicleId});
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_location_trip
      ON ${DatabaseConstants.locationPointsTable} (${DatabaseConstants.pointTripId});
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_location_trip_timestamp
      ON ${DatabaseConstants.locationPointsTable}
      (${DatabaseConstants.pointTripId}, ${DatabaseConstants.pointTimestamp});
    ''');
  }

  static Future<void> _migrationV14(Database db) async {
    await db.execute('''
      ALTER TABLE ${DatabaseConstants.tripsTable}
      ADD COLUMN ${DatabaseConstants.tripSavedRoute} TEXT;
    ''');
  }

  /// Preserves the historical segment schema when upgrading an older installation.
  static Future<void> _migrationV13(Database db) async {
    await db.execute(TripSegmentsTable.createTableV13);
    await createTripSegmentIndexes(db);
  }

  /// Indexes for the segment table. Shared with fresh installs.
  ///
  /// The second one is an invariant, not an optimisation: a trip may have at
  /// most one open segment, and a partial unique index is the only place that
  /// rule can be enforced where it cannot be forgotten. Recovery, resuming and
  /// mode changes all depend on it.
  static Future<void> createTripSegmentIndexes(Database db) async {
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_trip_segment_trip
      ON ${DatabaseConstants.tripSegmentsTable}
      (
        ${DatabaseConstants.tripSegmentTripId},
        ${DatabaseConstants.tripSegmentStartTime}
      );
    ''');

    await db.execute('''
      CREATE UNIQUE INDEX IF NOT EXISTS idx_trip_segment_open
      ON ${DatabaseConstants.tripSegmentsTable}
      (${DatabaseConstants.tripSegmentTripId})
      WHERE ${DatabaseConstants.tripSegmentEndTime} IS NULL;
    ''');
  }

  /// Tells navigation trips from tracked ones, and records what was planned.
  ///
  /// Nine additive columns and no data rewritten. The default of 'tracking'
  /// is a statement of fact: navigation did not exist before v12, so every
  /// existing trip was a tracked one. The destination and planned figures
  /// stay null, which for a tracked trip is exactly what they mean — and no
  /// existing statistic is touched, because distance, duration and speeds
  /// were measured from GPS and have nothing to do with any plan.
  static Future<void> _migrationV12(Database db) async {
    await db.execute('''
      ALTER TABLE ${DatabaseConstants.tripsTable}
      ADD COLUMN ${DatabaseConstants.tripType}
      TEXT NOT NULL DEFAULT 'tracking';
    ''');

    const nullableColumns = <String, String>{
      DatabaseConstants.tripDestinationLatitude: 'REAL',
      DatabaseConstants.tripDestinationLongitude: 'REAL',
      DatabaseConstants.tripDestinationName: 'TEXT',
      DatabaseConstants.tripPlannedDistance: 'REAL',
      DatabaseConstants.tripPlannedDuration: 'REAL',
      DatabaseConstants.tripFinalPlannedDistance: 'REAL',
      DatabaseConstants.tripFinalPlannedDuration: 'REAL',
      DatabaseConstants.tripRerouteCount: 'INTEGER',
    };

    for (final entry in nullableColumns.entries) {
      await db.execute('''
        ALTER TABLE ${DatabaseConstants.tripsTable}
        ADD COLUMN ${entry.key} ${entry.value};
      ''');
    }
  }

  /// Tells raster archives from vector ones.
  ///
  /// Three additive columns on the registry plus somewhere to keep a style
  /// the user supplies, and no data rewritten. The default of 'raster' is a
  /// statement of fact rather than a guess: before v11 a vector archive could
  /// not be imported at all, so every existing row is a raster archive.
  /// Schema and style stay null, which for a raster map is what they mean.
  static Future<void> _migrationV11(Database db) async {
    await db.execute('''
      ALTER TABLE ${DatabaseConstants.offlineMapsTable}
      ADD COLUMN ${DatabaseConstants.offlineMapContent}
      TEXT NOT NULL DEFAULT 'raster';
    ''');

    await db.execute('''
      ALTER TABLE ${DatabaseConstants.offlineMapsTable}
      ADD COLUMN ${DatabaseConstants.offlineMapSchema} TEXT;
    ''');

    await db.execute('''
      ALTER TABLE ${DatabaseConstants.offlineMapsTable}
      ADD COLUMN ${DatabaseConstants.offlineMapStyleId} TEXT;
    ''');

    await db.execute('''
      ALTER TABLE ${DatabaseConstants.offlineMapsTable}
      ADD COLUMN ${DatabaseConstants.offlineMapStyleJson} TEXT;
    ''');
  }

  /// The offline map registry.
  ///
  /// A new table and nothing else: no existing table is touched, so an install
  /// with no offline maps is indistinguishable from before. Holds metadata and
  /// a path — never an archive.
  static Future<void> _migrationV10(Database db) async {
    // The v10 shape, not today's: v11 adds three columns to this table, and
    // creating the current table here would leave that migration adding
    // columns that already exist.
    await db.execute(OfflineMapsTable.createTableV10);
    await createOfflineMapIndexes(db);
  }

  /// Index for finding usable maps quickly. Shared with fresh installs.
  static Future<void> createOfflineMapIndexes(Database db) async {
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_offline_map_status
      ON ${DatabaseConstants.offlineMapsTable}
      (${DatabaseConstants.offlineMapStatus});
    ''');
  }

  /// Adds the nullable historical field expected by older app builds.
  static Future<void> _migrationV9(Database db) async {
    await db.execute(
      'ALTER TABLE ${DatabaseConstants.tripsTable} '
      'ADD COLUMN ${DatabaseConstants.tripTravelMode} TEXT;',
    );
  }

  /// Recorded stops, and the observation counter behind GPS retention.
  ///
  /// Additive. Existing trips gain a null observation count, which reads as
  /// "not measured" rather than "zero fixes seen", and have no stops — which
  /// is true, because the app was not detecting any when they were recorded.
  static Future<void> _migrationV8(Database db) async {
    await db.execute(StopsTable.createTable);
    await db.execute(
      'ALTER TABLE ${DatabaseConstants.tripsTable} '
      'ADD COLUMN ${DatabaseConstants.tripObservedPointCount} INTEGER;',
    );

    await createStopIndexes(db);
  }

  /// Index for reading a trip's stops in order. Shared with fresh installs.
  static Future<void> createStopIndexes(Database db) async {
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_stop_trip
      ON ${DatabaseConstants.stopsTable}
      (${DatabaseConstants.stopTripId}, ${DatabaseConstants.stopStartTime});
    ''');
  }

  /// Records how long a trip was paused.
  ///
  /// Deliberately nullable with no default: a null means the trip predates
  /// pause accounting, which is different from a trip that was recorded
  /// straight through. Nothing existing is rewritten.
  static Future<void> _migrationV7(Database db) async {
    await db.execute(
      'ALTER TABLE ${DatabaseConstants.tripsTable} '
      'ADD COLUMN ${DatabaseConstants.tripPausedDuration} INTEGER;',
    );
  }

  /// Real fuel records and odometer history.
  ///
  /// Purely additive: two new tables and their indexes. Nothing on Vehicles or
  /// Trips is altered, so configured economy, price, and the current odometer
  /// all survive untouched.
  static Future<void> _migrationV6(Database db) async {
    await db.execute(FuelEntriesTable.createTable);
    await db.execute(OdometerReadingsTable.createTable);

    await createFuelIndexes(db);
  }

  /// Indexes for the fuel and odometer tables.
  ///
  /// Shared by the migration and fresh installs so both produce the same
  /// schema. Each is keyed by vehicle and time, which is how both are read.
  static Future<void> createFuelIndexes(Database db) async {
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_fuel_entry_vehicle
      ON ${DatabaseConstants.fuelEntriesTable}
      (
        ${DatabaseConstants.fuelEntryVehicleId},
        ${DatabaseConstants.fuelEntryRecordedAt}
      );
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_odometer_reading_vehicle
      ON ${DatabaseConstants.odometerReadingsTable}
      (
        ${DatabaseConstants.odometerReadingVehicleId},
        ${DatabaseConstants.odometerReadingRecordedAt}
      );
    ''');
  }

  /// Expands vehicles into a full profile.
  ///
  /// Every new column is nullable except isDefault, which defaults to 0, so
  /// existing vehicles keep their name and fuel settings and simply report the
  /// new fields as unset. fuelEconomy keeps its existing meaning (L/100 km);
  /// the new unit column only affects how it is displayed.
  static Future<void> _migrationV5(Database db) async {
    const columns = <String, String>{
      DatabaseConstants.vehicleMake: 'TEXT',
      DatabaseConstants.vehicleModel: 'TEXT',
      DatabaseConstants.vehicleVariant: 'TEXT',
      DatabaseConstants.vehicleModelYear: 'INTEGER',
      DatabaseConstants.vehicleRegistration: 'TEXT',
      DatabaseConstants.vehicleColor: 'TEXT',
      DatabaseConstants.vehicleFuelType: 'TEXT',
      DatabaseConstants.vehicleTransmission: 'TEXT',
      DatabaseConstants.vehicleDriveType: 'TEXT',
      DatabaseConstants.vehicleFuelEconomyUnit: 'TEXT',
      DatabaseConstants.vehicleTankCapacity: 'REAL',
      DatabaseConstants.vehicleOdometer: 'REAL',
    };

    for (final entry in columns.entries) {
      await db.execute(
        'ALTER TABLE ${DatabaseConstants.vehiclesTable} '
        'ADD COLUMN ${entry.key} ${entry.value};',
      );
    }

    await db.execute(
      'ALTER TABLE ${DatabaseConstants.vehiclesTable} '
      'ADD COLUMN ${DatabaseConstants.vehicleIsDefault} INTEGER NOT NULL '
      'DEFAULT 0;',
    );
  }

  static Future<void> _migrationV2(Database db) async {
    await db.execute(AppSettingsTable.createTable);
  }

  /// Adds optional, user-configured fuel settings to vehicles.
  ///
  /// Both columns are nullable with no default, so existing vehicles keep
  /// working and simply report fuel data as unavailable until configured.
  static Future<void> _migrationV3(Database db) async {
    await db.execute(
      'ALTER TABLE ${DatabaseConstants.vehiclesTable} '
      'ADD COLUMN ${DatabaseConstants.vehicleFuelEconomy} REAL;',
    );
    await db.execute(
      'ALTER TABLE ${DatabaseConstants.vehiclesTable} '
      'ADD COLUMN ${DatabaseConstants.vehicleFuelPrice} REAL;',
    );
  }

  /// Trip management: favourites, notes, and collections.
  ///
  /// Additive only. The new trip columns carry defaults so rows written before
  /// this migration stay valid, and the collection tables start empty, which is
  /// the correct state for an existing library.
  static Future<void> _migrationV4(Database db) async {
    await db.execute(
      'ALTER TABLE ${DatabaseConstants.tripsTable} '
      'ADD COLUMN ${DatabaseConstants.tripIsFavorite} INTEGER NOT NULL '
      'DEFAULT 0;',
    );
    await db.execute(
      'ALTER TABLE ${DatabaseConstants.tripsTable} '
      'ADD COLUMN ${DatabaseConstants.tripNotes} TEXT;',
    );

    await db.execute(CollectionsTable.createTable);
    await db.execute(TripCollectionsTable.createTable);

    await createCollectionIndexes(db);
  }

  /// Indexes for the collection join table.
  ///
  /// Shared by the migration and by fresh installs so both paths end up with an
  /// identical schema.
  static Future<void> createCollectionIndexes(Database db) async {
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_trip_collection_trip
      ON ${DatabaseConstants.tripCollectionsTable}
      (${DatabaseConstants.tripCollectionTripId});
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_trip_collection_collection
      ON ${DatabaseConstants.tripCollectionsTable}
      (${DatabaseConstants.tripCollectionCollectionId});
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_trip_favorite
      ON ${DatabaseConstants.tripsTable}
      (${DatabaseConstants.tripIsFavorite});
    ''');
  }
}
