import 'package:sqflite/sqflite.dart';

import 'database_constants.dart';
import 'tables/app_settings_table.dart';
import 'tables/collections_table.dart';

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
