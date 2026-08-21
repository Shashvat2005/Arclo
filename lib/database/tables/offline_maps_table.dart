import 'package:car_tracker/database/database_constants.dart';

/// Registry of offline maps on this device.
///
/// References only. The archive lives on the filesystem and is read in place;
/// storing a 2 GB map inside SQLite would double the space it occupies and
/// make every query touch it.
class OfflineMapsTable {
  OfflineMapsTable._();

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

      ${DatabaseConstants.offlineMapStatus} TEXT NOT NULL DEFAULT 'ready'
    );
  ''';
}
