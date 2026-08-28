import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:pmtiles/pmtiles.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Fixtures built from a **real** vector archive, not an idealised one.
///
/// Source: `india.mbtiles`, a 1.6 GB Shortbread extract of India produced by
/// tilemaker and distributed by BBBike (extract.bbbike.org), downloaded
/// 2026-08-18. Nothing that large belongs in a repository, so what is
/// preserved here is the part that broke:
///
///  * the archive's real `metadata` rows, verbatim;
///  * its real 26-layer Shortbread `vector_layers` document;
///  * one real tile — the smallest z7 tile in the archive, 119 bytes of
///    **gzipped** MVT, byte for byte as it is stored.
///
/// Two things about that file defeated the synthetic fixtures, and both are
/// reproduced here:
///
///  1. the tile data is gzipped, which the MBTiles spec says vector tiles
///     *should* be and which every real generator does. The synthetic
///     fixtures wrote bare protobuf, so the missing inflate step was invisible;
///  2. the schema is Shortbread, whose layer names overlap Protomaps on three
///     incidental words. It was identified as Protomaps and drawn with a
///     Protomaps style, every `source-layer` of which is absent.
abstract final class RealArchive {
  /// The `metadata` table of the real file, exactly as it is stored.
  static const Map<String, String> metadata = {
    'name': 'Shortbread',
    'type': 'baselayer',
    'version': '1.0',
    'description': 'Tile config for a simple vector tiles schema',
    'format': 'pbf',
    'minzoom': '0',
    'maxzoom': '14',
    'bounds': '67.674570,5.896067,97.419890,35.730910',
    'center': '82.547230,20.813489,7',
    'author': 'OpenStreetMap contributors, Geofabrik GmbH',
    'license': 'Open Database License 1.0',
  };

  /// The 26 layers the real archive declares in its `json` metadata row.
  static const List<String> layers = [
    'addresses',
    'aerialways',
    'boundaries',
    'boundary_labels',
    'bridges',
    'buildings',
    'dam_lines',
    'dam_polygons',
    'ferries',
    'land',
    'ocean',
    'pier_lines',
    'pier_polygons',
    'place_labels',
    'pois',
    'public_transport',
    'sites',
    'street_labels',
    'street_labels_points',
    'street_polygons',
    'streets',
    'streets_polygons_labels',
    'water_lines',
    'water_lines_labels',
    'water_polygons',
    'water_polygons_labels',
  ];

  /// The smallest z7 tile in the real archive, gzipped exactly as stored.
  ///
  /// Stored in TMS row 66, which is XYZ y 61 at z7 — so a reader
  /// that forgets to flip asks for the wrong tile and finds nothing.
  static const int tileZ = 7;
  static const int tileX = 88;
  static const int tileTmsRow = 66;
  static const int tileXyzY = 61;

  static const String _tileBase64 =
      'H4sIAAAAAAAA/5Oqq2DiYs1PTk3M02hQEJKUYFbi5/zDzCjFcM6yxYaB4awlvxALAwMjg5AYUIqHc4WDppQmA4OWFgNMHKJlhcMZSymgaqDcObgWCaAUH2cDUEsz0CgtoHlQGSnGSinGCiUmBQYA4FKAXYAAAAA=';

  /// The gzipped bytes, as they sit in the `tiles` table.
  static Uint8List get gzippedTile => base64Decode(_tileBase64);

  /// A second real tile, from the PMTiles build of the same extract.
  ///
  /// Here so an unclustered fixture can hold two tiles whose data is stored
  /// in the opposite order to their ids — the layout tilemaker produces, and
  /// the one a reader that assumed Hilbert ordering would get wrong. Kept as
  /// plain MVT because PMTiles declares its compression in the header and the
  /// writer re-compresses accordingly.
  static const int secondTileZ = 7;
  static const int secondTileX = 95;
  static const int secondTileY = 61;

  static const String _secondTileBase64 =
      'GrABeAIKBW9jZWFuKIAgEhYYAyIMCahAKRopAAAqKgAPEgQAAAEAEhgYAyIOCQDMORoAzTkp'
      'AADOOQ8SBAAAAQASGhgDIhAJgEDMORoAzTmBQAAAzjkPEgQAAAEAEhUYAyILCSkpGgAqKgAA'
      'KQ8SBAAAAQASGBgDIg4JgEApGoFAAAAqgkAADxIEAAABABIZGAMiDwmoQMw5GgDNOSkAAM45'
      'DxIEAAABABoBeRoBeCICIAA=';

  static Uint8List get secondTile => base64Decode(_secondTileBase64);

  /// The `json` metadata row, rebuilt from the real layer list.
  static String get vectorLayersJson => jsonEncode({
    'vector_layers': [
      for (final id in layers) {'id': id, 'fields': <String, String>{}},
    ],
  });
}

/// Writes a small MBTiles with the real archive's structure.
///
/// Same table shapes, same metadata rows, same gzipped tile bytes, same TMS
/// row numbering — everything the real file does, minus 1.6 GB of tiles.
Future<File> writeRealShapedMbTiles(String path) async {
  final db = await databaseFactoryFfi.openDatabase(
    path,
    options: OpenDatabaseOptions(singleInstance: false),
  );

  await db.execute(
    'CREATE TABLE metadata (name text, value text, UNIQUE (name))',
  );
  await db.execute(
    'CREATE TABLE tiles (zoom_level integer, tile_column integer, '
    'tile_row integer, tile_data blob)',
  );
  await db.execute(
    'CREATE UNIQUE INDEX tile_index on tiles '
    '(zoom_level, tile_column, tile_row)',
  );

  for (final entry in RealArchive.metadata.entries) {
    await db.insert('metadata', {'name': entry.key, 'value': entry.value});
  }
  await db.insert('metadata', {
    'name': 'json',
    'value': RealArchive.vectorLayersJson,
  });

  await db.insert('tiles', {
    'zoom_level': RealArchive.tileZ,
    'tile_column': RealArchive.tileX,
    'tile_row': RealArchive.tileTmsRow,
    'tile_data': RealArchive.gzippedTile,
  });

  await db.close();
  return File(path);
}

/// A directory this fixture family owns, cleared on entry.
Directory realFixtureDirectory(String name) {
  final directory = Directory(
    p.join(Directory.current.path, '.dart_tool', 'test_real_archives', name),
  );
  if (directory.existsSync()) directory.deleteSync(recursive: true);
  directory.createSync(recursive: true);
  return directory;
}

/// Writes a PMTiles archive shaped the way real writers shape them.
///
/// The synthetic fixture in `offline_fixtures.dart` is uncompressed throughout
/// and has a single-level directory — both legal, and neither what `pmtiles
/// convert`, Protomaps or planetiler actually emit. This one defaults to gzip
/// internal compression and gzip tiles, and can produce the shapes that get
/// refused so the refusal can be asserted.
///
/// With `clustered: false` it writes two tiles and lays their data out in the
/// *opposite* order to their ids, which is what tilemaker — and so every
/// BBBike and Geofabrik Shortbread extract — produces. A reader that assumed
/// Hilbert ordering would hand back the wrong tile for both ids.
Future<File> writeRealShapedPmTiles(
  String path, {
  int version = 3,
  bool clustered = true,
  int internalCompression = 2, // gzip
  int tileCompression = 2, // gzip
  bool withLeafDirectories = false,
}) async {
  List<int> pack(List<int> bytes) =>
      internalCompression == 2 ? gzip.encode(bytes) : bytes;
  List<int> packTile(List<int> bytes) =>
      tileCompression == 2 ? gzip.encode(bytes) : bytes;

  // The real archive stores gzipped MVT; PMTiles declares its compression in
  // the header instead, so the payload goes in as plain protobuf and is
  // re-compressed according to `tileCompression`.
  final first = packTile(gzip.decode(RealArchive.gzippedTile));
  final second = packTile(RealArchive.secondTile);

  final firstId = ZXY(
    RealArchive.tileZ,
    RealArchive.tileX,
    RealArchive.tileXyzY,
  ).toTileId();
  final secondId = ZXY(
    RealArchive.secondTileZ,
    RealArchive.secondTileX,
    RealArchive.secondTileY,
  ).toTileId();

  // Clustered: one tile, laid out the obvious way. Unclustered: both tiles,
  // with the higher id's data written first so the offsets run backwards
  // relative to the directory.
  final payloads = clustered
      ? [(id: firstId, bytes: first)]
      : [(id: secondId, bytes: second), (id: firstId, bytes: first)];

  final data = BytesBuilder();
  final placed = <int, ({int offset, int length})>{};
  for (final payload in payloads) {
    placed[payload.id] = (
      offset: data.length,
      length: payload.bytes.length,
    );
    data.add(payload.bytes);
  }
  final tileBytes = data.toBytes();

  // Directory entries are always sorted by tile id, clustered or not: that is
  // what the binary search over them requires. Only the data is out of order.
  final entries = [
    for (final id in placed.keys.toList()..sort())
      (id: id, offset: placed[id]!.offset, length: placed[id]!.length),
  ];

  List<int> serialiseDirectory(
    List<({int id, int offset, int length})> items, {
    required bool leafPointers,
  }) {
    final out = BytesBuilder()..add(_varint(items.length));
    var previous = 0;
    for (final item in items) {
      out.add(_varint(item.id - previous));
      previous = item.id;
    }
    for (var i = 0; i < items.length; i++) {
      out.add(_varint(leafPointers ? 0 : 1));
    }
    for (final item in items) {
      out.add(_varint(item.length));
    }
    for (final item in items) {
      out.add(_varint(item.offset + 1));
    }
    return out.toBytes();
  }

  final List<int> root;
  final List<int> leaves;

  if (withLeafDirectories) {
    final leaf = pack(serialiseDirectory(entries, leafPointers: false));
    leaves = leaf;
    root = pack(
      serialiseDirectory([
        (id: entries.first.id, offset: 0, length: leaf.length),
      ], leafPointers: true),
    );
  } else {
    root = pack(serialiseDirectory(entries, leafPointers: false));
    leaves = const [];
  }

  final metadata = pack(
    utf8.encode(
      jsonEncode({
        'name': RealArchive.metadata['name'],
        'vector_layers': [
          for (final layer in RealArchive.layers)
            {'id': layer, 'fields': <String, String>{}},
        ],
      }),
    ),
  );

  const headerLength = 127;
  final rootOffset = headerLength;
  final metadataOffset = rootOffset + root.length;
  final leafOffset = metadataOffset + metadata.length;
  final tileOffset = leafOffset + leaves.length;

  final header = ByteData(headerLength);
  final bytes = header.buffer.asUint8List();
  bytes.setRange(0, 7, 'PMTiles'.codeUnits);
  header.setUint8(0x07, version);
  header.setUint64(0x08, rootOffset, Endian.little);
  header.setUint64(0x10, root.length, Endian.little);
  header.setUint64(0x18, metadataOffset, Endian.little);
  header.setUint64(0x20, metadata.length, Endian.little);
  header.setUint64(0x28, leafOffset, Endian.little);
  header.setUint64(0x30, leaves.length, Endian.little);
  header.setUint64(0x38, tileOffset, Endian.little);
  header.setUint64(0x40, tileBytes.length, Endian.little);
  header.setUint64(0x48, entries.length, Endian.little);
  header.setUint64(0x50, entries.length, Endian.little);
  header.setUint64(0x58, entries.length, Endian.little);
  header.setUint8(0x60, clustered ? 1 : 0);
  header.setUint8(0x61, internalCompression);
  header.setUint8(0x62, tileCompression);
  header.setUint8(0x63, 1); // mvt
  header.setUint8(0x64, 0);
  header.setUint8(0x65, 14);
  _writePosition(header, 0x66, 67.674570, 5.896067);
  _writePosition(header, 0x6E, 97.419890, 35.730910);
  header.setUint8(0x76, 7);
  _writePosition(header, 0x77, 82.547230, 20.813489);

  final out = BytesBuilder()
    ..add(bytes)
    ..add(root)
    ..add(metadata)
    ..add(leaves)
    ..add(tileBytes);

  final file = File(path);
  await file.writeAsBytes(out.toBytes());
  return file;
}

void _writePosition(ByteData header, int offset, double lon, double lat) {
  header.setInt32(offset, (lon * 10000000).round(), Endian.little);
  header.setInt32(offset + 4, (lat * 10000000).round(), Endian.little);
}

Uint8List _varint(int value) {
  final out = <int>[];
  var remaining = value;
  while (remaining >= 0x80) {
    out.add((remaining & 0x7F) | 0x80);
    remaining >>= 7;
  }
  out.add(remaining);
  return Uint8List.fromList(out);
}
