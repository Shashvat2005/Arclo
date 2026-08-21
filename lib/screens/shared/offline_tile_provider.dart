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
///
/// The archive is always tried first. [fallback], when present, answers for
/// the tiles it does not hold — a hole in the coverage, or a zoom deeper than
/// it was built for. That ordering is what "Automatic" means once an archive
/// covers where you are: the local file is instant and free, and the network
/// only fills the gaps. In Offline-only mode there is no fallback at all,
/// because going to the network is precisely what the user asked the app not
/// to do.
class OfflineTileProvider extends TileProvider {
  OfflineTileProvider(this.source, {super.headers})
    : fallback = null,
      onFellBack = null;

  /// An archive backed by the network for whatever it cannot serve.
  ///
  /// The two providers share one headers map on purpose. [TileLayer] injects
  /// its `User-Agent` into the provider it is given *after* construction, and
  /// OpenStreetMap's tile policy requires an identifying agent — a wrapped
  /// provider with its own empty map would fetch their tiles anonymously.
  factory OfflineTileProvider.withNetworkFallback(
    OfflineTileSource source, {
    VoidCallback? onFellBack,
    TileProvider? network,
  }) {
    final headers = <String, String>{};

    return OfflineTileProvider._(
      source,
      headers: headers,
      fallback: network ?? NetworkTileProvider(headers: headers),
      onFellBack: onFellBack,
    );
  }

  OfflineTileProvider._(
    this.source, {
    required Map<String, String> headers,
    required this.fallback,
    required this.onFellBack,
  }) : super(headers: headers);

  final OfflineTileSource source;

  /// Where to look when the archive has nothing at these coordinates.
  final TileProvider? fallback;

  /// Called the first time a tile has to come from the network, so the host
  /// can say the archive is incomplete here without polling anything.
  final VoidCallback? onFellBack;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final network = fallback;

    return _TileImage(
      source: source,
      // Resolved lazily by the completer, so the common case — the archive
      // has the tile — never constructs a request at all.
      fallback: network == null
          ? null
          : () => network.getImage(coordinates, options),
      z: coordinates.z,
      x: coordinates.x,
      y: coordinates.y,
      onFellBack: onFellBack,
    );
  }

  @override
  void dispose() {
    // The archive belongs to OfflineMapService, which keeps it open across
    // screens; only the network client is ours to release.
    fallback?.dispose();
    super.dispose();
  }
}

/// One tile, from the archive if it has one and the network if not.
@immutable
class _TileImage extends ImageProvider<_TileImage> {
  const _TileImage({
    required this.source,
    required this.fallback,
    required this.z,
    required this.x,
    required this.y,
    this.onFellBack,
  });

  final OfflineTileSource source;
  final ImageProvider Function()? fallback;
  final int z;
  final int x;
  final int y;
  final VoidCallback? onFellBack;

  @override
  Future<_TileImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_TileImage key, ImageDecoderCallback decode) {
    return _TileCompleter(
      source: source,
      fallback: fallback,
      z: z,
      x: x,
      y: y,
      decode: decode,
      onFellBack: onFellBack,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _TileImage &&
      other.source == source &&
      other.z == z &&
      other.x == x &&
      other.y == y &&
      // Two otherwise identical tiles differ if one may go to the network and
      // the other may not, and caching them together would freeze whichever
      // resolved first into the other's mode.
      (other.fallback == null) == (fallback == null);

  @override
  int get hashCode => Object.hash(source, z, x, y, fallback == null);
}

/// Resolves one tile, archive first.
///
/// A hand-written completer rather than [MultiFrameImageStreamCompleter]
/// because the fallback is an [ImageProvider], not bytes. The obvious
/// alternative — resolve the network provider, then re-encode its decoded
/// frame to PNG so a codec can be built — decodes and encodes every online
/// tile twice, on the main isolate, while the user pans. Forwarding the
/// delegate's frames costs nothing instead.
class _TileCompleter extends ImageStreamCompleter {
  _TileCompleter({
    required OfflineTileSource source,
    required ImageProvider Function()? fallback,
    required int z,
    required int x,
    required int y,
    required ImageDecoderCallback decode,
    VoidCallback? onFellBack,
  }) {
    debugLabel = 'tile $z/$x/$y';
    _resolve(source, fallback, z, x, y, decode, onFellBack);
  }

  ImageStream? _delegate;
  ImageStreamListener? _listener;
  bool _disposed = false;

  Future<void> _resolve(
    OfflineTileSource source,
    ImageProvider Function()? fallback,
    int z,
    int x,
    int y,
    ImageDecoderCallback decode,
    VoidCallback? onFellBack,
  ) async {
    try {
      final bytes = await source.tile(z, x, y);

      if (bytes != null && bytes.isNotEmpty) {
        final codec = await decode(
          await ui.ImmutableBuffer.fromUint8List(bytes),
        );
        final frame = await codec.getNextFrame();

        // Map tiles are single-frame images. An animated WebP would show its
        // first frame, which is the right still picture of the ground.
        if (!_disposed) setImage(ImageInfo(image: frame.image, scale: 1));
        return;
      }
    } catch (error, stack) {
      // A tile the archive cannot produce is not a failure of the app, and
      // certainly not of the recording underneath. Try the network, and if
      // there is none, report it as a missing tile so flutter_map draws
      // nothing rather than an error glyph.
      if (fallback == null) {
        _fail(error, stack, z, x, y);
        return;
      }
    }

    if (_disposed) return;

    if (fallback == null) {
      _fail(const _MissingTile(), null, z, x, y);
      return;
    }

    onFellBack?.call();
    _forward(fallback());
  }

  /// Hands this tile over to [provider], relaying its frames as our own.
  void _forward(ImageProvider provider) {
    final stream = provider.resolve(ImageConfiguration.empty);

    final listener = ImageStreamListener(
      (info, _) {
        // Cloned because the frame belongs to the delegate's completer, which
        // disposes it once its own listeners go.
        if (!_disposed) setImage(info.clone());
      },
      onChunk: (event) {
        if (!_disposed) reportImageChunkEvent(event);
      },
      onError: (error, stack) {
        if (_disposed) return;
        reportError(
          exception: error,
          stack: stack,
          context: ErrorDescription('while loading a map tile'),
          silent: true,
        );
      },
    );

    _delegate = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  void _fail(Object error, StackTrace? stack, int z, int x, int y) {
    reportError(
      exception: error,
      stack: stack,
      context: ErrorDescription('while reading offline tile $z/$x/$y'),
      // Missing tiles are ordinary — archives are not dense — and logging
      // every one of them would bury real errors during a pan.
      silent: true,
    );
  }

  @override
  void onDisposed() {
    _disposed = true;

    final stream = _delegate;
    final listener = _listener;
    if (stream != null && listener != null) stream.removeListener(listener);

    _delegate = null;
    _listener = null;

    super.onDisposed();
  }
}

/// The archive holds no tile at these coordinates.
///
/// Normal, and the documented way to tell flutter_map to draw nothing.
class _MissingTile implements Exception {
  const _MissingTile();

  @override
  String toString() => 'No tile in the offline archive';
}
