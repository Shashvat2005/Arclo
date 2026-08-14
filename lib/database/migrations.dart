import 'package:sqflite/sqflite.dart';

import 'database_constants.dart';
import 'tables/app_settings_table.dart';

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

  static Future<void> _migrationV4(Database db) async {}
}
