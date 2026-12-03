import 'dart:io';

import 'package:car_tracker/database/database_constants.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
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
import 'tables/saved_places_tables.dart';

class DatabaseHelper {
  DatabaseHelper._();

  /// Singleton instance
  static final DatabaseHelper instance = DatabaseHelper._();

  Database? _database;
  Future<Database>? _opening;

  /// Returns the database instance.
  /// If it doesn't exist yet, it will be created.
  Future<Database> get database async {
    if (_database case final db?) return db;
    return _opening ??= _open();
  }

  Future<Database> _open() async {
    try {
      return _database = await _initializeDatabase();
    } finally {
      _opening = null;
    }
  }

  Future<String> databaseFilePath() async => join(
    Platform.isIOS
        ? (await getApplicationSupportDirectory()).path
        : await getDatabasesPath(),
    DatabaseConstants.databaseName,
  );

  Future<Database> _initializeDatabase() async {
    final path = await databaseFilePath();
    // sqflite's iOS default is Documents, which Arclo exposes in Files for
    // intentional exports. Move the live database outside that directory.
    final legacy = Platform.isIOS
        ? join(await getDatabasesPath(), DatabaseConstants.databaseName)
        : null;
    final hasLegacy =
        legacy != null && legacy != path && await File(legacy).exists();
    if (hasLegacy && !await File(path).exists()) {
      await _copyLegacyDatabase(legacy, path);
    }
    final db = await openDatabase(
      path,
      version: DatabaseConstants.databaseVersion,
      onConfigure: _onConfigure,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
    if (hasLegacy) await deleteDatabase(legacy);
    return db;
  }

  Future<void> _copyLegacyDatabase(String source, String destination) async {
    await File(destination).parent.create(recursive: true);
    final snapshot = await File(destination).parent.createTemp('.database-');
    final copy = File(join(snapshot.path, DatabaseConstants.databaseName));
    try {
      final old = await openReadOnlyDatabase(source);
      try {
        // Snapshot committed data, including records still in the WAL.
        await old.execute('VACUUM INTO ?', [copy.path]);
      } finally {
        await old.close();
      }
      final file = await copy.open(mode: FileMode.append);
      try {
        await file.flush();
      } finally {
        await file.close();
      }
      await copy.rename(destination);
    } finally {
      await snapshot.delete(recursive: true);
    }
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
    await SavedPlacesTables.create(db);

    // Create indexes
    await DatabaseMigrations.createTripIndexes(db);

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

  /// Deletes the entire database.
  /// Useful only during development/testing.
  Future<void> deleteDatabaseFile() async {
    await _opening;
    await deleteDatabase(await databaseFilePath());

    _database = null;
  }

  /// Closes the database connection.
  Future<void> close() async {
    final db = await database;

    await db.close();

    _database = null;
  }
}
