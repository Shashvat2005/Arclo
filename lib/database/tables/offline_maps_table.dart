import 'package:car_tracker/database/database_constants.dart';

/// Registry of offline maps on this device.
///
/// References only. The archive lives on the filesystem and is read in place;
/// storing a 2 GB map inside SQLite would double the space it occupies and
/// make every query touch it.
class OfflineMapsTable {
  OfflineMapsTable._();

  /// The table as it stood at schema v10.
  ///
  /// Frozen on purpose. [createTable] is the *current* shape and grows with
  /// the app; a migration has to build the table as it was when that
  /// migration ran, or an upgrade from v9 creates today's table and then
  /// tries to add columns it already has. Kept beside the live statement so
  /// the difference between the two is visible rather than archaeological.
  static const String createTableV10 =
      '''
    CREATE TABLE ${DatabaseConstants.offlineMapsTable} (

      ${DatabaseConstants.offlineMapId} INTEGER PRIMARY KEY AUTOINCREMENT,

      ${DatabaseConstants.offlineMapName} TEXT NOT NULL,
      ${DatabaseConstants.offlineMapFormat} TEXT NOT NULL,
      ${DatabaseConstants.offlineMapOrigin} TEXT NOT NULL,

      ${DatabaseConstants.offlineMapPath} TEXT NOT NULL UNIQUE,

      ${DatabaseConstants.offlineMapSizeBytes} INTEGER NOT NULL DEFAULT 0,
      ${DatabaseConstants.offlineMapCreatedAt} INTEGER NOT NULL,

      ${DatabaseConstants.offlineMapBounds} TEXT,

      ${DatabaseConstants.offlineMapMinZoom} INTEGER,
      ${DatabaseConstants.offlineMapMaxZoom} INTEGER,
      ${DatabaseConstants.offlineMapTileFormat} TEXT,
      ${DatabaseConstants.offlineMapSource} TEXT,

      ${DatabaseConstants.offlineMapStatus} TEXT NOT NULL DEFAULT 'ready'
    );
  ''';

  static const String createTable =
      '''
    CREATE TABLE ${DatabaseConstants.offlineMapsTable} (

      ${DatabaseConstants.offlineMapId} INTEGER PRIMARY KEY AUTOINCREMENT,

      ${DatabaseConstants.offlineMapName} TEXT NOT NULL,
      ${DatabaseConstants.offlineMapFormat} TEXT NOT NULL,
      ${DatabaseConstants.offlineMapOrigin} TEXT NOT NULL,

      -- Unique so the same archive cannot be registered twice.
      ${DatabaseConstants.offlineMapPath} TEXT NOT NULL UNIQUE,

      ${DatabaseConstants.offlineMapSizeBytes} INTEGER NOT NULL DEFAULT 0,
      ${DatabaseConstants.offlineMapCreatedAt} INTEGER NOT NULL,

      -- "west,south,east,north". Null when the archive declares no coverage.
      ${DatabaseConstants.offlineMapBounds} TEXT,

      ${DatabaseConstants.offlineMapMinZoom} INTEGER,
      ${DatabaseConstants.offlineMapMaxZoom} INTEGER,
      ${DatabaseConstants.offlineMapTileFormat} TEXT,
      ${DatabaseConstants.offlineMapSource} TEXT,

      ${DatabaseConstants.offlineMapStatus} TEXT NOT NULL DEFAULT 'ready',

      -- v11. 'raster' or 'vector'. Everything registered before v11 was
      -- raster by definition: vector archives were refused at import.
      ${DatabaseConstants.offlineMapContent} TEXT NOT NULL DEFAULT 'raster',

      -- Which vector schema the archive's layers belong to. Null for raster.
      ${DatabaseConstants.offlineMapSchema} TEXT,

      -- The style the user picked for this archive. Null means "the default
      -- for its schema", so a new bundled style reaches existing maps.
      ${DatabaseConstants.offlineMapStyleId} TEXT,

      -- A style the user supplied for this archive, as JSON.
      ${DatabaseConstants.offlineMapStyleJson} TEXT
    );
  ''';
}
