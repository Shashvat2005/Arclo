import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:path/path.dart' as p;
import 'package:fixnum/fixnum.dart';
import 'package:pmtiles/pmtiles.dart';
import 'package:vector_tile/raw/raw_vector_tile.dart' as mvt;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Real map files, built byte by byte.
///
/// The readers are only worth anything if they work on files a real tool
/// would produce, so the fixtures here are genuine archives — a working
/// SQLite MBTiles database and a spec-conformant PMTiles v3 archive — rather
/// than mocks of the readers' own expectations.

/// A tile body. Not a real PNG; the readers move bytes and never decode them.
Uint8List tileBytes(int z, int x, int y) =>
    Uint8List.fromList('tile-$z-$x-$y'.codeUnits);

/// A genuine PNG, [size] pixels square and one flat colour.
///
/// Hand-encoded rather than pulled from a constant so a test can ask for two
/// visibly different tiles and tell them apart afterwards. Needed wherever
/// the assertion is about what reaches the *image decoder* rather than what
/// reaches the reader: a placeholder byte string proves the plumbing carries
/// bytes, and proves nothing about whether flutter_map can draw them.
Uint8List pngBytes({int size = 2, int red = 0, int green = 0, int blue = 0}) {
  // One filter byte then RGB triples, per scanline.
  final raw = BytesBuilder();
  for (var y = 0; y < size; y++) {
    raw.addByte(0);
    for (var x = 0; x < size; x++) {
      raw
        ..addByte(red)
        ..addByte(green)
        ..addByte(blue);
    }
  }

  final header = BytesBuilder()
    ..add(_uint32(size))
    ..add(_uint32(size))
    ..addByte(8) // bit depth
    ..addByte(2) // colour type: truecolour
    ..addByte(0)
    ..addByte(0)
    ..addByte(0);

  return Uint8List.fromList([
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    ..._chunk('IHDR', header.toBytes()),
    ..._chunk('IDAT', Uint8List.fromList(zlib.encode(raw.toBytes()))),
    ..._chunk('IEND', Uint8List(0)),
  ]);
}

List<int> _uint32(int value) => [
  value >> 24 & 0xFF,
  value >> 16 & 0xFF,
  value >> 8 & 0xFF,
  value & 0xFF,
];

List<int> _chunk(String type, Uint8List body) {
  final payload = <int>[...type.codeUnits, ...body];
  return [..._uint32(body.length), ...payload, ..._uint32(_crc32(payload))];
}

int _crc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;

  for (final byte in bytes) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }

  return crc ^ 0xFFFFFFFF;
}

/// A genuine Mapbox Vector Tile holding one filled polygon per named layer.
///
/// Real protobuf, encoded with the same library the renderer decodes with, so
/// a test that draws one is testing the actual pipeline rather than a mock of
/// it. The polygon covers the whole tile, which makes "did this render?" a
/// question about pixel colour rather than about hairlines.
Uint8List mvtBytes({List<String> layers = const ['water']}) {
  // MoveTo(0,0), LineTo across and down the full 4096-unit extent, ClosePath.
  // Parameters are zigzag-encoded, so 4096 is 8192 and -4096 is 8191.
  const geometry = [9, 0, 0, 26, 8192, 0, 0, 8192, 8191, 0, 15];

  final encoded = [
    for (final name in layers)
      mvt.createVectorTileLayer(
        name: name,
        extent: 4096,
        version: 2,
        keys: ['class'],
        values: [mvt.createVectorTileValue(stringValue: 'fixture')],
        features: [
          mvt.createVectorTileFeature(
            id: Int64(1),
            tags: [0, 0],
            type: mvt.VectorTile_GeomType.POLYGON,
            geometry: geometry,
          ),
        ],
      ),
  ];

  return Uint8List.fromList(
    mvt.createVectorTile(layers: encoded).writeToBuffer(),
  );
}

/// The `json` metadata row a vector MBTiles archive carries.
String vectorLayersJson(List<String> layers) => jsonEncode({
  'vector_layers': [
    for (final name in layers) {'id': name, 'fields': <String, String>{}},
  ],
});

/// Writes an MBTiles archive at [path].
///
/// [tiles] are given in XYZ; they are stored flipped, the way the format
/// requires, so a reader that forgets to flip back fails these tests.
Future<File> writeMbTiles(
  String path, {
  String name = 'Test Map',
  String format = 'png',
  String? bounds = '55.0,24.8,55.6,25.4',
  int? minZoom = 8,
  int? maxZoom = 12,
  List<(int z, int x, int y)> tiles = const [(8, 100, 60)],
  bool includeMetadata = true,
  Uint8List Function(int z, int x, int y)? body,
  Map<String, String> extraMetadata = const {},
}) async {
  final file = File(path);
  if (file.existsSync()) file.deleteSync();

  final database = await databaseFactoryFfi.openDatabase(path);

  await database.execute('CREATE TABLE metadata (name TEXT, value TEXT);');
  await database.execute(
    'CREATE TABLE tiles ('
    'zoom_level INTEGER, tile_column INTEGER, '
    'tile_row INTEGER, tile_data BLOB);',
  );

  if (includeMetadata) {
    final rows = <String, String?>{
      'name': name,
      'format': format,
      'bounds': bounds,
      'minzoom': minZoom?.toString(),
      'maxzoom': maxZoom?.toString(),
    };

    rows.addAll(extraMetadata);

    for (final entry in rows.entries) {
      if (entry.value == null) continue;
      await database.insert('metadata', {
        'name': entry.key,
        'value': entry.value,
      });
    }
  }

  for (final (z, x, y) in tiles) {
    await database.insert('tiles', {
      'zoom_level': z,
      'tile_column': x,
      'tile_row': flipTmsRow(y, z),
      'tile_data': (body ?? tileBytes)(z, x, y),
    });
  }

  await database.close();
  return file;
}

/// A SQLite database carrying GeoPackage's application id.
Future<File> writeGeoPackage(String path) async {
  final database = await databaseFactoryFfi.openDatabase(path);
  await database.execute('CREATE TABLE gpkg_contents (table_name TEXT);');
  await database.close();

  // sqflite gives no way to set the application id, so it is stamped into the
  // header directly — which is exactly where the detector reads it from.
  final file = File(path);
  final bytes = await file.readAsBytes();
  bytes.setRange(0x44, 0x48, 'GPKG'.codeUnits);
  await file.writeAsBytes(bytes);

  return file;
}

/// Writes a vector MBTiles archive: MVT tiles, `format=pbf`, declared layers.
Future<File> writeVectorMbTiles(
  String path, {
  String name = 'Vector Map',
  List<String> layers = const ['earth', 'water', 'roads', 'places'],
  String? bounds = '55.0,24.8,55.6,25.4',
  int? minZoom = 8,
  int? maxZoom = 12,
  List<(int z, int x, int y)> tiles = const [(8, 100, 60)],
  bool declareLayers = true,
}) {
  return writeMbTiles(
    path,
    name: name,
    format: 'pbf',
    bounds: bounds,
    minZoom: minZoom,
    maxZoom: maxZoom,
    tiles: tiles,
    body: (_, _, _) => mvtBytes(layers: layers),
    extraMetadata: declareLayers
        ? {'json': vectorLayersJson(layers)}
        : const {},
  );
}

/// Writes a vector PMTiles archive: MVT tiles and a `vector_layers` document.
Future<File> writeVectorPmTiles(
  String path, {
  String name = 'Vector PMTiles',
  List<String> layers = const ['earth', 'water', 'roads', 'places'],
  int minZoom = 8,
  int maxZoom = 12,
  List<(int z, int x, int y)> tiles = const [(8, 100, 60)],
  bool declareLayers = true,
}) {
  return writePmTiles(
    path,
    name: name,
    // Spec tile type 1 is mvt.
    tileType: 1,
    minZoom: minZoom,
    maxZoom: maxZoom,
    tiles: tiles,
    body: (_, _, _) => mvtBytes(layers: layers),
    vectorLayers: declareLayers ? layers : null,
  );
}

/// Writes a spec-conformant PMTiles v3 archive at [path].
///
/// Uncompressed throughout, which the spec permits, so the fixture stays
/// readable and the test is about the reader rather than about gzip.
Future<File> writePmTiles(
  String path, {
  String name = 'Test PMTiles',
  int tileType = 2, // png
  int minZoom = 8,
  int maxZoom = 12,
  double west = 55.0,
  double south = 24.8,
  double east = 55.6,
  double north = 25.4,
  List<(int z, int x, int y)> tiles = const [(8, 100, 60)],
  Uint8List Function(int z, int x, int y)? body,
  List<String>? vectorLayers,
}) async {
  final entries = [
    for (final (z, x, y) in tiles)
      (id: ZXY(z, x, y).toTileId(), z: z, x: x, y: y),
  ]..sort((a, b) => a.id.compareTo(b.id));

  // Tile data, laid out back to back.
  final tileData = BytesBuilder();
  final placed = <({int id, int offset, int length})>[];
  for (final entry in entries) {
    final bytes = (body ?? tileBytes)(entry.z, entry.x, entry.y);
    placed.add((id: entry.id, offset: tileData.length, length: bytes.length));
    tileData.add(bytes);
  }

  final root = _directory(placed);
  final metadata = Uint8List.fromList(
    utf8.encode(
      jsonEncode({
        'name': name,
        if (vectorLayers != null)
          'vector_layers': [
            for (final layer in vectorLayers)
              {'id': layer, 'fields': <String, String>{}},
          ],
      }),
    ),
  );

  const headerLength = 127;
  final rootOffset = headerLength;
  final metadataOffset = rootOffset + root.length;
  final leafOffset = metadataOffset + metadata.length;
  final tileOffset = leafOffset; // No leaf directories in this fixture.

  final header = ByteData(headerLength);
  final bytes = header.buffer.asUint8List();

  bytes.setRange(0, 7, 'PMTiles'.codeUnits);
  header.setUint8(0x07, 3);
  header.setUint64(0x08, rootOffset, Endian.little);
  header.setUint64(0x10, root.length, Endian.little);
  header.setUint64(0x18, metadataOffset, Endian.little);
  header.setUint64(0x20, metadata.length, Endian.little);
  header.setUint64(0x28, leafOffset, Endian.little);
  header.setUint64(0x30, 0, Endian.little);
  header.setUint64(0x38, tileOffset, Endian.little);
  header.setUint64(0x40, tileData.length, Endian.little);
  header.setUint64(0x48, placed.length, Endian.little);
  header.setUint64(0x50, placed.length, Endian.little);
  header.setUint64(0x58, placed.length, Endian.little);
  header.setUint8(0x60, 1); // clustered
  header.setUint8(0x61, 1); // internal compression: none
  header.setUint8(0x62, 1); // tile compression: none
  header.setUint8(0x63, tileType);
  header.setUint8(0x64, minZoom);
  header.setUint8(0x65, maxZoom);
  _writePosition(header, 0x66, west, south);
  _writePosition(header, 0x6E, east, north);
  header.setUint8(0x76, minZoom);
  _writePosition(header, 0x77, (west + east) / 2, (south + north) / 2);

  final out = BytesBuilder()
    ..add(bytes)
    ..add(root)
    ..add(metadata)
    ..add(tileData.toBytes());

  final file = File(path);
  await file.writeAsBytes(out.toBytes());
  return file;
}

void _writePosition(ByteData header, int offset, double lon, double lat) {
  header.setInt32(offset, (lon * 10000000).round(), Endian.little);
  header.setInt32(offset + 4, (lat * 10000000).round(), Endian.little);
}

/// Serialises a PMTiles directory: delta ids, run lengths, lengths, offsets.
Uint8List _directory(List<({int id, int offset, int length})> entries) {
  final out = BytesBuilder()..add(_varint(entries.length));

  var previous = 0;
  for (final entry in entries) {
    out.add(_varint(entry.id - previous));
    previous = entry.id;
  }

  for (var i = 0; i < entries.length; i++) {
    out.add(_varint(1)); // run length
  }
  for (final entry in entries) {
    out.add(_varint(entry.length));
  }
  for (final entry in entries) {
    // Offsets are stored plus one; zero means "immediately after the
    // previous entry".
    out.add(_varint(entry.offset + 1));
  }

  return out.toBytes();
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

/// A directory this test file alone owns, cleared on entry.
Directory fixtureDirectory(String name) {
  final directory = Directory(
    p.join(Directory.current.path, '.dart_tool', 'test_offline_maps', name),
  );

  if (directory.existsSync()) directory.deleteSync(recursive: true);
  directory.createSync(recursive: true);

  return directory;
}
