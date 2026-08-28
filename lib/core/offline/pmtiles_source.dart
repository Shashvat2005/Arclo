import 'dart:io';

import 'package:car_tracker/core/offline/geo_bounds.dart';
import 'package:car_tracker/core/offline/map_file_inspector.dart';
import 'package:car_tracker/core/offline/offline_map_format.dart';
import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:car_tracker/core/offline/pmtiles_reader.dart';
import 'package:car_tracker/core/offline/vector/vector_schema.dart';
import 'package:flutter/foundation.dart';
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
    required this.content,
    required this.vectorLayers,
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
  final TileContent content;

  @override
  final Set<String> vectorLayers;

  @override
  OfflineMapFormat get format => OfflineMapFormat.pmtiles;

  // Derived rather than stored: the layer names are the evidence, and two
  // sources of truth for the same answer is how they drift apart.
  @override
  VectorSchema get schema => VectorSchema.identify(vectorLayers);

  static Future<PmTilesSource> open(String path) async {
    late final PmTilesArchive archive;

    try {
      archive = await openPmTilesFile(File(path));
    } catch (e) {
      // Every one of these used to be reported as "header could not be read",
      // which is how intact, precisely-diagnosable files — an older revision,
      // a brotli one — were shown to the user as a broken header. The file is
      // usually fine; this build just cannot read that particular shape, and
      // saying which one it is turns a dead end into one command.
      throw _classify(e);
    }

    try {
      final header = archive.header;
      final isVector = header.tileType == TileType.mvt;
      final tileFormat = isVector ? 'mvt' : _formatFor(header.tileType);

      // Neither a raster nor MVT: an encoding this app has no path for at
      // all. `mlt` — MapLibre's newer vector format — lands here, and saying
      // so beats copying two gigabytes for a blank map.
      if (tileFormat == null) {
        throw OfflineMapException(
          MapProblem.tileEncodingUnsupported,
          header.tileType.name,
        );
      }

      // A raster the image decoder cannot open is refused for the same reason
      // and at the same moment. Vector tiles skip the check: their bytes are
      // geometry and never reach an image decoder.
      if (!isVector && !drawableTileFormats.contains(tileFormat)) {
        throw OfflineMapException(
          MapProblem.tileEncodingUnsupported,
          tileFormat,
        );
      }

      if (header.minZoom > header.maxZoom) {
        throw const OfflineMapException(MapProblem.corrupt, 'zoom range');
      }

      final metadata = await _metadataOf(archive);

      return PmTilesSource._(
        archive: archive,
        bounds: _boundsOf(header),
        minZoom: header.minZoom,
        maxZoom: header.maxZoom,
        tileFormat: tileFormat,
        name: _nameOf(metadata),
        content: isVector ? TileContent.vector : TileContent.raster,
        vectorLayers: isVector ? _vectorLayersOf(metadata) : const {},
      );
    } catch (e) {
      await archive.close();
      if (e is OfflineMapException) rethrow;
      throw _classify(e);
    }
  }

  /// Turns a reader failure into the specific reason it happened.
  ///
  /// The `pmtiles` package signals these as `UnsupportedError` with a message
  /// and no structured type, so the message is what there is to read. Matched
  /// loosely and defaulting to [MapProblem.corrupt], because a wrong guess
  /// here should fall back to the honest "something is wrong with this file"
  /// rather than to a confident and incorrect instruction.
  @visibleForTesting
  static OfflineMapException classifyOpenFailure(Object error) =>
      _classify(error);

  static OfflineMapException _classify(Object error) {
    final message = error.toString().toLowerCase();

    if (message.contains('version') && message.contains('2')) {
      return const OfflineMapException(
        MapProblem.pmtilesVersionTooOld,
        'PMTiles v2',
      );
    }

    if (message.contains('brotli')) {
      return const OfflineMapException(
        MapProblem.compressionUnsupported,
        'brotli',
      );
    }

    if (message.contains('zstd')) {
      return const OfflineMapException(
        MapProblem.compressionUnsupported,
        'zstd',
      );
    }

    return const OfflineMapException(
      MapProblem.corrupt,
      'the header could not be read',
    );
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
        content: source.content,
        schema: source.schema,
        vectorLayers: source.vectorLayers,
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
      if (bytes.isEmpty) return null;

      // The archive's declared `tileCompression` has already been applied by
      // the reader. This catches the archives that declare `none` and store
      // gzip regardless, and keeps both formats behaving the same way.
      return inflateTilePayload(Uint8List.fromList(bytes));
    } catch (_) {
      // A hole in the archive, not a failure of the app.
      return null;
    }
  }

  @override
  Future<void> close() => _archive.close();

  @override
  bool coversZoom(int zoom) => zoom >= minZoom && zoom <= maxZoom;

  /// The raster encodings PMTiles can declare.
  ///
  /// Null means an encoding with no path at all — `mlt`, or a type this
  /// reader does not know. AVIF is named rather than dropped so the refusal
  /// can say which encoding it was; [drawableTileFormats] decides whether it
  /// will draw. MVT is handled before this is reached.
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

  /// The archive's metadata document, or an empty map.
  ///
  /// Optional in the format, so its absence is never an error.
  static Future<Map<Object?, Object?>> _metadataOf(
    PmTilesArchive archive,
  ) async {
    try {
      final metadata = await archive.metadata;
      return metadata is Map ? metadata : const {};
    } catch (_) {
      return const {};
    }
  }

  static String _nameOf(Map<Object?, Object?> metadata) {
    final name = metadata['name'];
    return name is String ? name.trim() : '';
  }

  /// The layer names a vector archive declares, from `vector_layers`.
  ///
  /// The only place a PMTiles archive says what its features are called, and
  /// so the only way to know which styles could draw it.
  static Set<String> _vectorLayersOf(Map<Object?, Object?> metadata) {
    final layers = metadata['vector_layers'];
    if (layers is! List) return const {};

    return {
      for (final layer in layers)
        if (layer is Map && layer['id'] is String)
          (layer['id'] as String).toLowerCase(),
    };
  }
}
