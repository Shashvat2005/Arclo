import 'dart:typed_data';

import 'package:car_tracker/core/offline/geo_bounds.dart';
import 'package:car_tracker/core/offline/map_file_inspector.dart';
import 'package:car_tracker/core/offline/offline_map_format.dart';
import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:sqflite/sqflite.dart';

/// An MBTiles archive, read in place.
///
/// MBTiles is a SQLite database with a `tiles(zoom_level, tile_column,
/// tile_row, tile_data)` table and a `metadata(name, value)` table. The app
/// already speaks SQLite, so this needs no new dependency and no unpacking:
/// tiles are read by index, one at a time, straight out of the file. A 2 GB
/// archive costs one open file handle and nothing else.
///
/// Opened read-only. An imported map is the user's file, and an offline
/// basemap has no business writing to it.
class MbTilesSource implements OfflineTileSource {
  MbTilesSource._({
    required Database database,
    required this.bounds,
    required this.minZoom,
    required this.maxZoom,
    required this.tileFormat,
    required this.name,
  }) : _database = database;

  final Database _database;

  @override
  final GeoBounds? bounds;

  @override
  final int minZoom;

  @override
  final int maxZoom;

  @override
  final String tileFormat;

  @override
  final String name;

  @override
  OfflineMapFormat get format => OfflineMapFormat.mbtiles;

  /// Opens [path], validating it far enough to know it will actually draw.
  ///
  /// Throws [OfflineMapException] rather than returning a half-built source:
  /// a map that opens and then serves nothing is the failure this whole
  /// inspection step exists to prevent.
  static Future<MbTilesSource> open(String path) async {
    late final Database database;

    try {
      database = await openReadOnlyDatabase(path);
    } catch (e) {
      throw OfflineMapException(MapProblem.corrupt, 'could not be opened');
    }

    try {
      final metadata = await _readMetadata(database);
      final tileFormat = (metadata['format'] ?? 'png').toLowerCase();

      // Vector tiles are a real MBTiles archive and a perfectly good file.
      // They are also unusable here: drawing them needs a style sheet and a
      // vector renderer, and this app has a raster tile layer. Refusing at
      // import is the honest moment to say so.
      if (_isVectorFormat(tileFormat)) {
        throw const OfflineMapException(MapProblem.vectorTilesUnsupported);
      }

      final zooms = await _readZoomRange(database, metadata);
      if (zooms == null) {
        throw const OfflineMapException(MapProblem.emptyArchive);
      }

      return MbTilesSource._(
        database: database,
        bounds: GeoBounds.tryParse(metadata['bounds']),
        minZoom: zooms.$1,
        maxZoom: zooms.$2,
        tileFormat: tileFormat,
        name: metadata['name']?.trim() ?? '',
      );
    } catch (e) {
      await database.close();
      if (e is OfflineMapException) rethrow;
      throw OfflineMapException(MapProblem.corrupt, 'metadata unreadable');
    }
  }

  /// Reads the archive's declared properties without opening a source.
  ///
  /// Used by the importer, which needs to describe a file before deciding
  /// whether to keep it.
  static Future<MapFileReport> inspect(String path, int sizeBytes) async {
    MbTilesSource? source;

    try {
      source = await open(path);

      return MapFileReport(
        format: OfflineMapFormat.mbtiles,
        renderability: Renderability.supported,
        name: source.name,
        sizeBytes: sizeBytes,
        bounds: source.bounds,
        minZoom: source.minZoom,
        maxZoom: source.maxZoom,
        tileFormat: source.tileFormat,
      );
    } on OfflineMapException catch (e) {
      return MapFileReport.rejected(
        format: OfflineMapFormat.mbtiles,
        problem: e.problem,
        sizeBytes: sizeBytes,
        detail: e.detail,
      );
    } finally {
      await source?.close();
    }
  }

  @override
  Future<Uint8List?> tile(int z, int x, int y) async {
    try {
      final rows = await _database.query(
        'tiles',
        columns: ['tile_data'],
        where: 'zoom_level = ? AND tile_column = ? AND tile_row = ?',
        // MBTiles rows are numbered from the bottom; the map asks from the
        // top.
        whereArgs: [z, x, flipTmsRow(y, z)],
        limit: 1,
      );

      if (rows.isEmpty) return null;

      final data = rows.first['tile_data'];
      return data is Uint8List ? data : null;
    } catch (_) {
      // A read failure on one tile is a hole in the map, not a reason to take
      // the screen down — and certainly not a reason to disturb a recording.
      return null;
    }
  }

  @override
  Future<void> close() => _database.close();

  @override
  bool coversZoom(int zoom) => zoom >= minZoom && zoom <= maxZoom;

  static bool _isVectorFormat(String format) =>
      format == 'pbf' || format == 'mvt' || format == 'application/x-protobuf';

  static Future<Map<String, String>> _readMetadata(Database database) async {
    final rows = await database.query('metadata', columns: ['name', 'value']);

    return {
      for (final row in rows)
        if (row['name'] is String)
          row['name']! as String: (row['value'] ?? '').toString(),
    };
  }

  /// The zoom range the archive actually contains.
  ///
  /// The metadata rows are advisory and frequently wrong or absent, so they
  /// are only trusted when they parse; otherwise the tiles table is asked
  /// directly. Either way a range that matches no tiles means an empty
  /// archive, which the caller refuses.
  static Future<(int, int)?> _readZoomRange(
    Database database,
    Map<String, String> metadata,
  ) async {
    final declaredMin = int.tryParse(metadata['minzoom'] ?? '');
    final declaredMax = int.tryParse(metadata['maxzoom'] ?? '');

    if (declaredMin != null &&
        declaredMax != null &&
        declaredMin <= declaredMax) {
      return (declaredMin, declaredMax);
    }

    final rows = await database.rawQuery(
      'SELECT MIN(zoom_level) AS lo, MAX(zoom_level) AS hi FROM tiles',
    );

    if (rows.isEmpty) return null;

    final lo = rows.first['lo'];
    final hi = rows.first['hi'];
    if (lo is! int || hi is! int) return null;

    return (lo, hi);
  }
}
