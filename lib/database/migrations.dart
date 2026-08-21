import 'package:sqflite/sqflite.dart';

import 'database_constants.dart';
import 'tables/app_settings_table.dart';
import 'tables/collections_table.dart';
import 'tables/fuel_tables.dart';
import 'tables/offline_maps_table.dart';
import 'tables/stops_table.dart';

class DatabaseMigrations {
  DatabaseMigrations._();

  static Future<void> run(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _migrationV2(db);
    }

    if (oldVersion < 3) {
      await _migrationV3(db);
    }

    if (oldVersion < 4) {
      await _migrationV4(db);
    }

    if (oldVersion < 5) {
      await _migrationV5(db);
    }

    if (oldVersion < 6) {
      await _migrationV6(db);
    }

    if (oldVersion < 7) {
      await _migrationV7(db);
    }

    if (oldVersion < 8) {
      await _migrationV8(db);
    }

    if (oldVersion < 9) {
      await _migrationV9(db);
    }

    if (oldVersion < 10) {
      await _migrationV10(db);
    }
  }

  /// The offline map registry.
  ///
  /// A new table and nothing else: no existing table is touched, so an install
  /// with no offline maps is indistinguishable from before. Holds metadata and
  /// a path — never an archive.
  static Future<void> _migrationV10(Database db) async {
    await db.execute(OfflineMapsTable.createTable);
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

  /// Records how the user was travelling.
  ///
  /// Additive and nullable with no default, matching v7 and v8. A null means
  /// the trip predates travel modes — the app only recorded drives then, so
  /// presenting it as a car trip is honest, but the column keeps the two apart
  /// rather than backfilling and claiming a choice was made. No existing
  /// statistics are touched: distance, duration and speeds were computed under
  /// the car profile, and rewriting them under a different one would be
  /// inventing data.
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
