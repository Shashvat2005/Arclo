import 'dart:io';
import 'dart:typed_data';

import 'package:car_tracker/core/offline/geo_bounds.dart';
import 'package:car_tracker/core/offline/map_file_inspector.dart';
import 'package:car_tracker/core/offline/offline_map_format.dart';
import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:pmtiles/pmtiles.dart';

/// A PMTiles archive, read in place.
///
/// PMTiles keeps a header, a directory tree and the tile data in one file, and
/// is designed to be read by range: a tile lookup walks the root directory,
/// then at most two leaf directories, then reads the tile's bytes. Nothing is
/// unpacked, and a multi-gigabyte archive costs one file handle.
///
/// The header carries the bounds and zoom range directly, which makes coverage
/// checks exact rather than inferred.
class PmTilesSource implements OfflineTileSource {
  PmTilesSource._({
    required PmTilesArchive archive,
    required this.bounds,
    required this.minZoom,
    required this.maxZoom,
    required this.tileFormat,
    required this.name,
  }) : _archive = archive;

  final PmTilesArchive _archive;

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
  OfflineMapFormat get format => OfflineMapFormat.pmtiles;

  static Future<PmTilesSource> open(String path) async {
    late final PmTilesArchive archive;

    try {
      archive = await PmTilesArchive.fromFile(File(path));
    } catch (e) {
      throw const OfflineMapException(
        MapProblem.corrupt,
        'header could not be read',
      );
    }

    try {
      final header = archive.header;
      final tileFormat = _formatFor(header.tileType);

      // mvt is a valid PMTiles archive and unusable here, for the same reason
      // vector MBTiles is: no style sheet, no vector renderer.
      if (tileFormat == null) {
        throw const OfflineMapException(MapProblem.vectorTilesUnsupported);
      }

      if (header.minZoom > header.maxZoom) {
        throw const OfflineMapException(MapProblem.corrupt, 'zoom range');
      }

      return PmTilesSource._(
        archive: archive,
        bounds: _boundsOf(header),
        minZoom: header.minZoom,
        maxZoom: header.maxZoom,
        tileFormat: tileFormat,
        name: await _nameOf(archive),
      );
    } catch (e) {
      await archive.close();
      if (e is OfflineMapException) rethrow;
      throw const OfflineMapException(MapProblem.corrupt);
    }
  }

  static Future<MapFileReport> inspect(String path, int sizeBytes) async {
    PmTilesSource? source;

    try {
      source = await open(path);

      return MapFileReport(
        format: OfflineMapFormat.pmtiles,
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
        format: OfflineMapFormat.pmtiles,
        problem: e.problem,
        sizeBytes: sizeBytes,
        detail: e.detail,
        // A vector archive is not damaged, so the report says which of the two
        // it is; the sheet then explains rather than accuses.
      );
    } finally {
      await source?.close();
    }
  }

  @override
  Future<Uint8List?> tile(int z, int x, int y) async {
    // Outside the archive's own range there is nothing to look up, and asking
    // anyway walks the directory tree for no reason on every pan.
    if (!coversZoom(z)) return null;

    try {
      final entry = await _archive.tile(ZXY(z, x, y).toTileId());
      final bytes = entry.bytes();
      return bytes.isEmpty ? null : Uint8List.fromList(bytes);
    } catch (_) {
      // A hole in the archive, not a failure of the app.
      return null;
    }
  }

  @override
  Future<void> close() => _archive.close();

  @override
  bool coversZoom(int zoom) => zoom >= minZoom && zoom <= maxZoom;

  /// The raster formats this app can hand to an image decoder.
  ///
  /// Null for anything else, which currently means `mvt`.
  static String? _formatFor(TileType type) => switch (type) {
    TileType.png => 'png',
    TileType.jpeg => 'jpg',
    TileType.webp => 'webp',
    TileType.avif => 'avif',
    _ => null,
  };

  static GeoBounds? _boundsOf(Header header) {
    try {
      final min = header.minPosition;
      final max = header.maxPosition;

      final bounds = GeoBounds(
        west: min.longitude,
        south: min.latitude,
        east: max.longitude,
        north: max.latitude,
      ).normalized();

      // An archive that declares a degenerate box is telling us nothing, and
      // "no declared coverage" is a more honest reading than a zero-area one.
      return bounds.isValid && bounds.span > 0 ? bounds : null;
    } catch (_) {
      return null;
    }
  }

  static Future<String> _nameOf(PmTilesArchive archive) async {
    try {
      final metadata = await archive.metadata;
      if (metadata is Map && metadata['name'] is String) {
        return (metadata['name'] as String).trim();
      }
    } catch (_) {
      // Metadata is optional; a nameless archive is still a good archive.
    }
    return '';
  }
}
