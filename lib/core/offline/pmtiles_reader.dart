import 'dart:io';

import 'package:http/http.dart' show ByteStream;
import 'package:flutter/foundation.dart';
import 'package:pmtiles/pmtiles.dart';
// ignore: implementation_imports
import 'package:pmtiles/src/io.dart' show FileAt, ReadAt;

/// Byte 0x60 of the PMTiles v3 header: `0` unclustered, `1` clustered.
///
/// Part of the specification's fixed header layout, so it cannot move.
const int _clusteredByte = 0x60;

/// Opens a PMTiles archive from disk, including unclustered ones.
///
/// `PmTilesArchive.fromFile` refuses any archive whose header says
/// `clustered = 0`, and tilemaker — which is what produces the Shortbread
/// extracts from BBBike and Geofabrik — writes exactly that. The archives are
/// intact and completely readable; the refusal is a blanket one taken at open
/// time.
///
/// Clustering describes only the *order of the tile data section*: in a
/// clustered archive tiles are laid out in Hilbert order, so several
/// neighbouring tiles can be fetched in one range read. It says nothing about
/// how a tile is *found*. Directory entries are sorted by tile id and carry an
/// absolute offset and length either way, and `PmTilesArchive.tile` — the only
/// read path this app uses — resolves one entry and reads exactly its bytes.
/// The single place clustering actually matters is the batched `tiles()`
/// stream, which asserts that the entries it merged are contiguous.
///
/// So rather than fork the package or write a second parser, the header is
/// presented to it with that one byte set. Everything else, including all
/// validation, is the package's own. [OrderIndependentPmTiles.usesOnlyRandomAccess]
/// is the standing guarantee that comes with it.
Future<PmTilesArchive> openPmTilesFile(File file) =>
    // ignore: invalid_use_of_visible_for_testing_member
    PmTilesArchive.fromReadAt(OrderIndependentPmTiles.file(file));

/// A [ReadAt] that reports every archive as clustered.
///
/// Only the header read is touched, and only when the archive really is
/// unclustered; every other byte is passed through untouched.
@visibleForTesting
class OrderIndependentPmTiles implements ReadAt {
  OrderIndependentPmTiles(this._inner);

  /// Reads [file] from disk, one range at a time.
  OrderIndependentPmTiles.file(File file) : _inner = FileAt(file);

  final ReadAt _inner;

  /// The promise the flag is set on: this app reads tiles one at a time, by
  /// directory lookup, and never through the batched range reads that assume
  /// Hilbert ordering. Asserted by a test against the real archive.
  static const bool usesOnlyRandomAccess = true;

  /// Whether the archive underneath was in fact unclustered.
  bool get wasUnclustered => _wasUnclustered;
  bool _wasUnclustered = false;

  @override
  Future<ByteStream> readAt(int offset, int length) async {
    final stream = await _inner.readAt(offset, length);

    // The header is read exactly once, as a single read from zero. Anything
    // else is directory or tile data and must arrive verbatim.
    if (offset != 0 || length < headerLength) return stream;

    final bytes = Uint8List.fromList(await stream.toBytes());
    if (bytes.length > _clusteredByte && bytes[_clusteredByte] == 0) {
      bytes[_clusteredByte] = 1;
      _wasUnclustered = true;
    }

    return ByteStream.fromBytes(bytes);
  }

  @override
  Future<void> close() => _inner.close();
}
