import 'dart:async';
import 'dart:ui' as ui;

import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

/// Serves flutter_map from an offline archive.
///
/// The whole offline subsystem meets flutter_map here, in one class. Above it
/// nothing knows the tiles came from a file; below it the archive does not
/// know it is being drawn.
///
/// Tiles are read one at a time, on demand. Nothing is unpacked and nothing is
/// held: panning across a 2 GB archive touches only the tiles on screen.
class OfflineTileProvider extends TileProvider {
  OfflineTileProvider(this.source);

  final OfflineTileSource source;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return _OfflineTileImage(
      source: source,
      z: coordinates.z,
      x: coordinates.x,
      y: coordinates.y,
    );
  }
}

/// Falls back to an archive when the network cannot answer.
///
/// Wraps the ordinary network provider and hands a failed fetch to the offline
/// source instead of showing a hole. This is what "Automatic" means, and it is
/// the only place the two worlds touch.
///
/// A failure here is always a blank tile and never an exception: the map is
/// allowed to be incomplete, and nothing about a missing tile may reach the
/// recording running underneath it.
class FallbackTileProvider extends TileProvider {
  FallbackTileProvider({
    required this.online,
    required this.offline,
    this.onFellBack,
  });

  final TileProvider online;
  final OfflineTileSource offline;

  /// Called the first time a tile has to come from the archive, so the UI can
  /// tell the user the map went offline without polling anything.
  final VoidCallback? onFellBack;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return _FallbackTileImage(
      online: online.getImage(coordinates, options),
      source: offline,
      z: coordinates.z,
      x: coordinates.x,
      y: coordinates.y,
      onFellBack: onFellBack,
    );
  }
}

/// One tile, decoded from archive bytes.
@immutable
class _OfflineTileImage extends ImageProvider<_OfflineTileImage> {
  const _OfflineTileImage({
    required this.source,
    required this.z,
    required this.x,
    required this.y,
  });

  final OfflineTileSource source;
  final int z;
  final int x;
  final int y;

  @override
  Future<_OfflineTileImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _OfflineTileImage key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _decode(decode),
      scale: 1,
      debugLabel: 'offline z$z/$x/$y',
    );
  }

  Future<ui.Codec> _decode(ImageDecoderCallback decode) async {
    final bytes = await source.tile(z, x, y);

    // A tile the archive does not hold is normal — archives are not dense —
    // and throwing here is how flutter_map is told to draw nothing rather
    // than an error glyph.
    if (bytes == null || bytes.isEmpty) {
      throw _MissingTile(z, x, y);
    }

    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) =>
      other is _OfflineTileImage &&
      other.source == source &&
      other.z == z &&
      other.x == x &&
      other.y == y;

  @override
  int get hashCode => Object.hash(source, z, x, y);
}

/// One tile, from the network if possible and the archive if not.
@immutable
class _FallbackTileImage extends ImageProvider<_FallbackTileImage> {
  const _FallbackTileImage({
    required this.online,
    required this.source,
    required this.z,
    required this.x,
    required this.y,
    this.onFellBack,
  });

  final ImageProvider online;
  final OfflineTileSource source;
  final int z;
  final int x;
  final int y;
  final VoidCallback? onFellBack;

  @override
  Future<_FallbackTileImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _FallbackTileImage key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _decode(decode),
      scale: 1,
      debugLabel: 'fallback z$z/$x/$y',
    );
  }

  Future<ui.Codec> _decode(ImageDecoderCallback decode) async {
    try {
      return await _fromOnline(decode);
    } catch (_) {
      // No connection, a timeout, a 404, a dead tile server: from the map's
      // point of view these are all the same event, and the archive is the
      // answer to all of them.
      onFellBack?.call();

      final bytes = await source.tile(z, x, y);
      if (bytes == null || bytes.isEmpty) throw _MissingTile(z, x, y);

      return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    }
  }

  /// Resolves the wrapped provider and waits for its bytes.
  Future<ui.Codec> _fromOnline(ImageDecoderCallback decode) async {
    final completer = Completer<Uint8List>();
    final stream = online.resolve(ImageConfiguration.empty);

    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (image, _) async {
        stream.removeListener(listener);
        // The frame is already decoded, so it is re-encoded rather than
        // decoded twice. Only reached on the happy path.
        final data = await image.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (completer.isCompleted) return;
        if (data == null) {
          completer.completeError(const _OnlineTileFailed());
        } else {
          completer.complete(data.buffer.asUint8List());
        }
      },
      onError: (error, stackTrace) {
        stream.removeListener(listener);
        if (!completer.isCompleted) completer.completeError(error);
      },
    );

    stream.addListener(listener);

    final bytes = await completer.future;
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) =>
      other is _FallbackTileImage &&
      other.online == online &&
      other.source == source &&
      other.z == z &&
      other.x == x &&
      other.y == y;

  @override
  int get hashCode => Object.hash(online, source, z, x, y);
}

class _MissingTile implements Exception {
  const _MissingTile(this.z, this.x, this.y);

  final int z;
  final int x;
  final int y;

  @override
  String toString() => 'No tile at $z/$x/$y';
}

class _OnlineTileFailed implements Exception {
  const _OnlineTileFailed();
}
