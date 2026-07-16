import 'package:sqflite/sqflite.dart';

class DatabaseMigrations {
  DatabaseMigrations._();

  static Future<void> run(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {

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
    // Example:
    // await db.execute('ALTER TABLE Trips ADD COLUMN weather TEXT;');
  }

  static Future<void> _migrationV3(Database db) async {
    // Example:
    // await db.execute('CREATE TABLE FuelStops (...);');
  }

  static Future<void> _migrationV4(Database db) async {}
}