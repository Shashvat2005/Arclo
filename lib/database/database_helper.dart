import 'package:car_tracker/database/database_constants.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import 'migrations.dart';
import 'tables/location_points_table.dart';
import 'tables/trips_table.dart';
import 'tables/vehicles_table.dart';
import 'tables/app_settings_table.dart';
import 'tables/collections_table.dart';
import 'tables/fuel_tables.dart';
import 'tables/offline_maps_table.dart';
import 'tables/stops_table.dart';
import 'tables/trip_segments_table.dart';

class DatabaseHelper {
  DatabaseHelper._();

  /// Singleton instance
  static final DatabaseHelper instance = DatabaseHelper._();

  static Database? _database;

  /// Returns the database instance.
  /// If it doesn't exist yet, it will be created.
  Future<Database> get database async {
    if (_database != null) {
      return _database!;
    }

    _database = await _initializeDatabase();
    return _database!;
  }

  /// Creates or opens the SQLite database.

  Future<Database> _initializeDatabase() async {
    final databasePath = await getDatabasesPath();

    final path = join(databasePath, DatabaseConstants.databaseName);

    return await openDatabase(
      path,
      version: DatabaseConstants.databaseVersion,
      onConfigure: _onConfigure,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  /// Runs before database creation.
  /// Used to enable foreign key support.
  Future<void> _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON;');
  }

  /// Called only once when the database is first created.
  Future<void> _onCreate(Database db, int version) async {
    // Create tables
    await db.execute(VehiclesTable.createTable);
    await db.execute(TripsTable.createTable);
    await db.execute(LocationPointsTable.createTable);
    await db.execute(AppSettingsTable.createTable);
    await db.execute(CollectionsTable.createTable);
    await db.execute(TripCollectionsTable.createTable);
    await db.execute(FuelEntriesTable.createTable);
    await db.execute(OdometerReadingsTable.createTable);
    await db.execute(StopsTable.createTable);
    await db.execute(TripSegmentsTable.createTable);
    await db.execute(OfflineMapsTable.createTable);

    // Create indexes
    await _createIndexes(db);

    // Shared with the v4 migration so both paths produce the same schema.
    await DatabaseMigrations.createCollectionIndexes(db);
    await DatabaseMigrations.createFuelIndexes(db);
    await DatabaseMigrations.createStopIndexes(db);
    await DatabaseMigrations.createOfflineMapIndexes(db);
    await DatabaseMigrations.createTripSegmentIndexes(db);
  }

  /// Called whenever the database version increases.
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    await DatabaseMigrations.run(db, oldVersion, newVersion);
  }

  /// Creates indexes for faster queries.
  Future<void> _createIndexes(Database db) async {
    await db.execute('''
      CREATE INDEX idx_trip_vehicle
      ON ${DatabaseConstants.tripsTable}
      (${DatabaseConstants.tripVehicleId});
    ''');

    await db.execute('''
      CREATE INDEX idx_location_trip
      ON ${DatabaseConstants.locationPointsTable}
      (${DatabaseConstants.pointTripId});
    ''');

    await db.execute('''
      CREATE INDEX idx_location_trip_timestamp
      ON ${DatabaseConstants.locationPointsTable}
      (
        ${DatabaseConstants.pointTripId},
        ${DatabaseConstants.pointTimestamp}
      );
    ''');
  }

  /// Deletes the entire database.
  /// Useful only during development/testing.
  Future<void> deleteDatabaseFile() async {
    final databasePath = await getDatabasesPath();

    final path = join(databasePath, DatabaseConstants.databaseName);

    await deleteDatabase(path);

    _database = null;
  }

  /// Closes the database connection.
  Future<void> close() async {
    final db = await database;

    await db.close();

    _database = null;
  }
}
