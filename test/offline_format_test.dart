import 'dart:io';
import 'dart:typed_data';

import 'package:car_tracker/core/offline/geo_bounds.dart';
import 'package:car_tracker/core/offline/map_file_inspector.dart';
import 'package:car_tracker/core/offline/mbtiles_source.dart';
import 'package:car_tracker/core/offline/offline_map_format.dart';
import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:car_tracker/core/offline/pmtiles_source.dart';
import 'package:car_tracker/core/offline/vector/vector_schema.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/offline_fixtures.dart';

late Directory dir;

String at(String name) => p.join(dir.path, name);

Future<File> write(String name, List<int> bytes) async {
  final file = File(at(name));
  await file.writeAsBytes(bytes);
  return file;
}

Future<File> writeText(String name, String text) async {
  final file = File(at(name));
  await file.writeAsString(text);
  return file;
}

/// A minimal TIFF header, optionally carrying a GeoTIFF tag.
Uint8List tiff({required bool georeferenced}) {
  final out = BytesBuilder();
  final header = ByteData(8);

  header.setUint8(0, 0x49);
  header.setUint8(1, 0x49);
  header.setUint16(2, 42, Endian.little);
  header.setUint32(4, 8, Endian.little);
  out.add(header.buffer.asUint8List());

  // One IFD entry: ModelTiepoint (33922) when georeferenced, ImageWidth
  // (256) when it is just a picture.
  final ifd = ByteData(2 + 12 + 4);
  ifd.setUint16(0, 1, Endian.little);
  ifd.setUint16(2, georeferenced ? 33922 : 256, Endian.little);
  ifd.setUint16(4, 12, Endian.little);
  ifd.setUint32(6, 6, Endian.little);
  ifd.setUint32(10, 0, Endian.little);
  out.add(ifd.buffer.asUint8List());

  return out.toBytes();
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() => dir = fixtureDirectory('offline_format'));

  group('detection reads the file, not the name', () {
    test('an MBTiles archive is recognised', () async {
      final file = await writeMbTiles(at('map.mbtiles'));

      expect(await MapFileInspector.detect(file), OfflineMapFormat.mbtiles);
    });

    test('and is still recognised under a misleading extension', () async {
      // The user renamed it, or their download tool did. The bytes decide.
      final file = await writeMbTiles(at('holiday-photos.jpg'));

      expect(await MapFileInspector.detect(file), OfflineMapFormat.mbtiles);
    });

    test('a PMTiles archive is recognised', () async {
      final file = await writePmTiles(at('map.pmtiles'));

      expect(await MapFileInspector.detect(file), OfflineMapFormat.pmtiles);
    });

    test('a GeoPackage is told apart from an MBTiles', () async {
      // Both are SQLite. Only the application id in the header separates
      // them, and getting this wrong means opening a GeoPackage as MBTiles
      // and reporting "damaged" about a perfectly good file.
      final gpkg = await writeGeoPackage(at('data.gpkg'));
      final mbtiles = await writeMbTiles(at('data.mbtiles'));

      expect(await MapFileInspector.detect(gpkg), OfflineMapFormat.geoPackage);
      expect(await MapFileInspector.detect(mbtiles), OfflineMapFormat.mbtiles);
    });

    test('a Mapsforge map is recognised by its magic', () async {
      final bytes = Uint8List(512);
      bytes.setRange(
        0,
        MapFileInspector.mapsforgeMagic.length,
        MapFileInspector.mapsforgeMagic.codeUnits,
      );
      await File(at('oman.map')).writeAsBytes(bytes);

      expect(
        await MapFileInspector.detect(File(at('oman.map'))),
        OfflineMapFormat.mapsforge,
      );
    });

    test('raw OSM PBF is recognised, and is not a map', () async {
      // The real opening of an .osm.pbf: a big-endian BlobHeader length, then
      // a protobuf whose first field is the type string.
      final header = <int>[
        0x0A, 0x09, // field 1, length 9
        ...'OSMHeader'.codeUnits,
        0x18, 0x40, // field 3 (datasize)
      ];

      final bytes = BytesBuilder()
        ..add([0, 0, 0, header.length])
        ..add(header)
        ..add(List<int>.filled(64, 0));

      await File(at('india.osm.pbf')).writeAsBytes(bytes.toBytes());

      final format = await MapFileInspector.detect(File(at('india.osm.pbf')));
      expect(format, OfflineMapFormat.osmPbf);

      // The whole point of detecting it: somebody who downloads india.osm.pbf
      // has the raw data a map is built from, and must not be told it is a
      // basemap.
      expect(format.kind, OfflineMapKind.unusable);
    });

    test('a file that merely mentions OSMHeader is not a PBF', () async {
      await File(at('notes.txt')).writeAsString(
        'Remember to convert the OSMHeader thing before the trip',
      );

      expect(
        await MapFileInspector.detect(File(at('notes.txt'))),
        isNot(OfflineMapFormat.osmPbf),
      );
    });

    test('a Garmin IMG is recognised by its signature', () async {
      final bytes = Uint8List(512);
      bytes.setRange(0x10, 0x16, 'DSKIMG'.codeUnits);

      expect(
        await MapFileInspector.detect(await write('gmapsupp.img', bytes)),
        OfflineMapFormat.garminImg,
      );
    });

    test('including the XOR-obfuscated kind', () async {
      // Byte zero is an XOR key applied to the whole file. Checking only the
      // plain signature would miss a large share of real Garmin maps.
      const key = 0x6D;
      final bytes = Uint8List(512);
      bytes[0] = key;
      for (var i = 0; i < 6; i++) {
        bytes[0x10 + i] = 'DSKIMG'.codeUnits[i] ^ key;
      }

      expect(
        await MapFileInspector.detect(await write('scrambled.img', bytes)),
        OfflineMapFormat.garminImg,
      );
    });

    test('a Garmin demo map is recognised too', () async {
      final bytes = Uint8List(512);
      bytes.setRange(0x10, 0x16, 'DSDIMG'.codeUnits);

      expect(
        await MapFileInspector.detect(await write('demo.img', bytes)),
        OfflineMapFormat.garminImg,
      );
    });

    test('a disk image called .img is not a Garmin map', () async {
      // The case that makes extension-based detection dangerous.
      final bytes = Uint8List(512);
      bytes.setRange(0, 4, [0x00, 0x01, 0x02, 0x03]);

      expect(
        await MapFileInspector.detect(await write('ubuntu.img', bytes)),
        OfflineMapFormat.unknown,
      );
    });

    test('a georeferenced TIFF is told apart from a photograph', () async {
      expect(
        await MapFileInspector.detect(
          await write('scan.tif', tiff(georeferenced: true)),
        ),
        OfflineMapFormat.geoTiff,
      );

      // A picture saved as TIFF is not a map, and importing one would put
      // somebody's holiday snap under a route.
      expect(
        await MapFileInspector.detect(
          await write('cat.tif', tiff(georeferenced: false)),
        ),
        OfflineMapFormat.plainTiff,
      );
    });

    test('KML and GPX are told apart by their root element', () async {
      final kml = await writeText(
        'places.kml',
        '<?xml version="1.0"?><kml xmlns="http://www.opengis.net/kml/2.2">'
            '<Document/></kml>',
      );
      final gpx = await writeText(
        'ride.gpx',
        '<?xml version="1.0"?><gpx version="1.1"><trk/></gpx>',
      );

      expect(await MapFileInspector.detect(kml), OfflineMapFormat.kml);
      expect(await MapFileInspector.detect(gpx), OfflineMapFormat.gpx);
    });

    test('a KMZ is a ZIP, and an ordinary ZIP is not a KMZ', () async {
      final zipBytes = Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 0, 0, 0, 0]);

      expect(
        await MapFileInspector.detect(await write('tour.kmz', zipBytes)),
        OfflineMapFormat.kmz,
      );
      expect(
        await MapFileInspector.detect(await write('archive.zip', zipBytes)),
        OfflineMapFormat.unknown,
      );
    });

    test('nonsense is nonsense', () async {
      expect(
        await MapFileInspector.detect(await write('random.bin', [1, 2, 3, 4])),
        OfflineMapFormat.unknown,
      );
      expect(
        await MapFileInspector.detect(await write('empty.mbtiles', [])),
        OfflineMapFormat.unknown,
      );
    });

    test('a file that cannot be read is not a crash', () async {
      expect(
        await MapFileInspector.detect(File(at('does-not-exist.mbtiles'))),
        OfflineMapFormat.unknown,
      );
    });
  });

  group('what each format is for', () {
    test('tile archives are basemaps and tracks are overlays', () {
      expect(OfflineMapFormat.mbtiles.kind, OfflineMapKind.basemap);
      expect(OfflineMapFormat.pmtiles.kind, OfflineMapKind.basemap);
      expect(OfflineMapFormat.garminImg.kind, OfflineMapKind.basemap);

      // A GPX is a recorded ride. Calling it a basemap would put a route
      // where the map should be.
      expect(OfflineMapFormat.gpx.kind, OfflineMapKind.overlay);
      expect(OfflineMapFormat.kml.kind, OfflineMapKind.overlay);
      expect(OfflineMapFormat.kmz.kind, OfflineMapKind.overlay);

      expect(OfflineMapFormat.plainTiff.kind, OfflineMapKind.unusable);
      expect(OfflineMapFormat.unknown.kind, OfflineMapKind.unusable);
    });
  });

  group('reading an MBTiles archive', () {
    test('metadata, bounds and zoom come back as declared', () async {
      await writeMbTiles(
        at('dubai.mbtiles'),
        name: 'Dubai',
        bounds: '55.0,24.8,55.6,25.4',
        minZoom: 8,
        maxZoom: 14,
      );

      final source = await MbTilesSource.open(at('dubai.mbtiles'));
      addTearDown(source.close);

      expect(source.name, 'Dubai');
      expect(source.tileFormat, 'png');
      expect(source.minZoom, 8);
      expect(source.maxZoom, 14);
      expect(
        source.bounds,
        const GeoBounds(west: 55, south: 24.8, east: 55.6, north: 25.4),
      );
    });

    test('a tile comes back for the coordinates the map asks in', () async {
      // The archive stores TMS rows; the map asks in XYZ. A reader that
      // forgets to flip returns the wrong tile, and the map looks plausible
      // and is mirrored — worse than a map that does not draw.
      await writeMbTiles(at('t.mbtiles'), tiles: [(8, 100, 60)]);

      final source = await MbTilesSource.open(at('t.mbtiles'));
      addTearDown(source.close);

      expect(await source.tile(8, 100, 60), tileBytes(8, 100, 60));
    });

    test('a missing tile is null, not an error', () async {
      await writeMbTiles(at('sparse.mbtiles'), tiles: [(8, 100, 60)]);

      final source = await MbTilesSource.open(at('sparse.mbtiles'));
      addTearDown(source.close);

      // Archives are not dense. A hole is normal and must not throw.
      expect(await source.tile(8, 101, 60), isNull);
    });

    test('the zoom range is measured when the metadata omits it', () async {
      await writeMbTiles(
        at('nozoom.mbtiles'),
        minZoom: null,
        maxZoom: null,
        tiles: [(9, 1, 1), (11, 2, 2)],
      );

      final source = await MbTilesSource.open(at('nozoom.mbtiles'));
      addTearDown(source.close);

      expect(source.minZoom, 9);
      expect(source.maxZoom, 11);
    });

    test('a vector archive opens as vector, and is importable', () async {
      // Inverted deliberately. This test used to assert that a vector MBTiles
      // was refused, which was true and honest while the app had only a
      // raster tile layer. It now has a vector renderer, so refusing one
      // would be the wrong answer.
      await writeVectorMbTiles(at('vector.mbtiles'));

      final report = await MbTilesSource.inspect(at('vector.mbtiles'), 1024);

      expect(report.canImport, isTrue);
      expect(report.content, TileContent.vector);
      expect(report.schema, VectorSchema.protomaps);
      expect(report.problem, isNull);
    });

    test('an archive with no tiles at all is refused', () async {
      await writeMbTiles(
        at('empty.mbtiles'),
        tiles: const [],
        minZoom: null,
        maxZoom: null,
      );

      final report = await MbTilesSource.inspect(at('empty.mbtiles'), 1024);

      expect(report.problem, MapProblem.emptyArchive);
    });

    test('a truncated database is reported as damaged', () async {
      await writeMbTiles(at('broken.mbtiles'));
      final file = File(at('broken.mbtiles'));
      final bytes = await file.readAsBytes();
      await file.writeAsBytes(bytes.sublist(0, bytes.length ~/ 3));

      final report = await MbTilesSource.inspect(at('broken.mbtiles'), 1024);

      expect(report.canImport, isFalse);
      expect(report.problem, isNotNull);
    });

    test('a good archive inspects as importable', () async {
      await writeMbTiles(at('good.mbtiles'), name: 'Oman');

      final report = await MbTilesSource.inspect(at('good.mbtiles'), 4096);

      expect(report.canImport, isTrue);
      expect(report.format, OfflineMapFormat.mbtiles);
      expect(report.kind, OfflineMapKind.basemap);
      expect(report.name, 'Oman');
      expect(report.hasCoverage, isTrue);
      expect(report.sizeBytes, 4096);
    });
  });

  group('reading a PMTiles archive', () {
    test('header bounds and zoom come back as written', () async {
      await writePmTiles(
        at('uae.pmtiles'),
        name: 'UAE',
        minZoom: 6,
        maxZoom: 13,
        west: 51.5,
        south: 22.6,
        east: 56.4,
        north: 26.1,
      );

      final source = await PmTilesSource.open(at('uae.pmtiles'));
      addTearDown(source.close);

      expect(source.name, 'UAE');
      expect(source.minZoom, 6);
      expect(source.maxZoom, 13);
      expect(source.tileFormat, 'png');
      expect(source.bounds!.west, closeTo(51.5, 1e-6));
      expect(source.bounds!.north, closeTo(26.1, 1e-6));
    });

    test('a tile comes back by z/x/y', () async {
      await writePmTiles(at('t.pmtiles'), tiles: [(8, 100, 60), (9, 200, 121)]);

      final source = await PmTilesSource.open(at('t.pmtiles'));
      addTearDown(source.close);

      expect(await source.tile(8, 100, 60), tileBytes(8, 100, 60));
      expect(await source.tile(9, 200, 121), tileBytes(9, 200, 121));
    });

    test('a missing tile is null, not an error', () async {
      await writePmTiles(at('sparse.pmtiles'), tiles: [(8, 100, 60)]);

      final source = await PmTilesSource.open(at('sparse.pmtiles'));
      addTearDown(source.close);

      expect(await source.tile(8, 101, 60), isNull);
    });

    test('a zoom outside the archive is not even looked up', () async {
      await writePmTiles(at('z.pmtiles'), minZoom: 8, maxZoom: 10);

      final source = await PmTilesSource.open(at('z.pmtiles'));
      addTearDown(source.close);

      expect(source.coversZoom(7), isFalse);
      expect(source.coversZoom(9), isTrue);
      expect(await source.tile(15, 1, 1), isNull);
    });

    test('a vector archive opens as vector, and is importable', () async {
      // Inverted for the same reason as its MBTiles twin above.
      await writeVectorPmTiles(at('vector.pmtiles'));

      final report = await PmTilesSource.inspect(at('vector.pmtiles'), 1024);

      expect(report.canImport, isTrue);
      expect(report.content, TileContent.vector);
      expect(report.tileFormat, 'mvt');
    });

    test('a truncated archive is reported as damaged', () async {
      await writePmTiles(at('broken.pmtiles'));
      final file = File(at('broken.pmtiles'));
      await file.writeAsBytes((await file.readAsBytes()).sublist(0, 40));

      final report = await PmTilesSource.inspect(at('broken.pmtiles'), 1024);

      expect(report.canImport, isFalse);
      expect(report.problem, MapProblem.corrupt);
    });

    test('a good archive inspects as importable', () async {
      await writePmTiles(at('good.pmtiles'), name: 'Muscat');

      final report = await PmTilesSource.inspect(at('good.pmtiles'), 2048);

      expect(report.canImport, isTrue);
      expect(report.name, 'Muscat');
      expect(report.hasCoverage, isTrue);
    });
  });

  group('tile row conversion', () {
    test('XYZ and TMS are inverses of each other', () {
      for (final zoom in [0, 1, 8, 14]) {
        for (final y in [0, 1, (1 << zoom) - 1]) {
          expect(flipTmsRow(flipTmsRow(y, zoom), zoom), y);
        }
      }
    });

    test('the top row becomes the bottom row', () {
      expect(flipTmsRow(0, 8), 255);
      expect(flipTmsRow(255, 8), 0);
    });
  });
}
