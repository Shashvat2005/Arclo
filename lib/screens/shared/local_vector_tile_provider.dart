import 'dart:typed_data';

import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:flutter/widgets.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as vtr;

Widget buildLocalVectorLayer({
  Key? key,
  required vtr.Theme theme,
  required OfflineTileSource source,
}) {
  final provider = LocalVectorTileProvider(source);
  return VectorTileLayer(
    key: key,
    theme: theme,
    tileProviders: TileProviders({
      for (final name in theme.tileSources) name: provider,
    }),
    fileCacheMaximumSizeInBytes: 0,
    concurrency: 4,
  );
}

/// Feeds `vector_map_tiles` from an archive on this device.
///
/// The vector-tile ecosystem assumes tiles arrive over HTTP; this is the one
/// class that says otherwise. It reads MVT bytes straight out of an MBTiles
/// database or a PMTiles archive by coordinate, so a vector basemap works in
/// airplane mode for exactly the same reason a raster one does.
///
/// Deliberately the same [OfflineTileSource] the raster path uses. Vector and
/// raster archives differ in what the bytes *mean*, not in how they are
/// found, and giving each its own reader would have meant two implementations
/// of MBTiles and two of PMTiles.
class LocalVectorTileProvider extends VectorTileProvider {
  LocalVectorTileProvider(this.source);

  final OfflineTileSource source;

  @override
  int get maximumZoom => source.maxZoom;

  @override
  int get minimumZoom => source.minZoom;

  @override
  TileOffset get tileOffset => TileOffset.DEFAULT;

  @override
  TileProviderType get type => TileProviderType.vector;

  @override
  Future<Uint8List> provide(TileIdentity tile) async {
    final Uint8List? bytes;

    try {
      bytes = await source.tile(tile.z, tile.x, tile.y);
    } catch (e) {
      // A read that failed might succeed next time — a transient file-system
      // error, a database busy for a moment. Worth retrying, and never worth
      // propagating: the recording underneath does not read tiles.
      throw ProviderException(
        message: 'Could not read tile ${tile.z}/${tile.x}/${tile.y}',
        retryable: Retryable.retry,
      );
    }

    if (bytes == null || bytes.isEmpty) {
      // A hole in the archive. Archives are not dense, and retrying would
      // just read the same absence again.
      throw ProviderException(
        message: 'No tile at ${tile.z}/${tile.x}/${tile.y}',
        retryable: Retryable.none,
      );
    }

    return bytes;
  }
}
