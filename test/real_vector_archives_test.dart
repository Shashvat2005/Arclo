import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/core/offline/geo_bounds.dart';
import 'package:car_tracker/core/offline/map_file_inspector.dart';
import 'package:car_tracker/core/offline/offline_map_format.dart';
import 'package:car_tracker/core/offline/mbtiles_source.dart';
import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:car_tracker/core/offline/pmtiles_reader.dart';
import 'package:car_tracker/core/offline/pmtiles_source.dart';
import 'package:car_tracker/core/offline/vector/map_style_sheet.dart';
import 'package:car_tracker/core/offline/vector/vector_schema.dart';
import 'package:car_tracker/models/offline_map.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vector_tile/vector_tile.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as vtr;

import 'support/real_archive_fixtures.dart';

late Directory dir;

/// Rasterises one tile through a style and reports the centre pixel.
///
/// The only question that matters here. Every other assertion in this file is
/// a step on the way to it, and the bug being regressed was one where all of
/// those steps passed and this produced nothing.
Future<({String colour, int alpha})> centrePixel(
  WidgetTester tester, {
  required vtr.Theme theme,
  required Uint8List mvt,
  required String source,
  double zoom = 7,
  int size = 64,
}) async {
  late final ({String colour, int alpha}) result;

  await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(size / 256);

    final model = vtr.TileFactory(
      theme,
      const vtr.Logger.noop(),
    ).create(VectorTile.fromBytes(bytes: mvt));

    vtr.Renderer(theme: theme).render(
      canvas,
      vtr.TileSource(tileset: vtr.Tileset({source: model})),
      zoomScaleFactor: 1,
      zoom: zoom,
      rotation: 0,
    );

    final image = await recorder.endRecording().toImage(size, size);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();

    final d = data!;
    final offset = ((size ~/ 2) * size + size ~/ 2) * 4;
    String hex(int v) => v.toRadixString(16).padLeft(2, '0');

    result = (
      colour:
          '#${hex(d.getUint8(offset))}'
          '${hex(d.getUint8(offset + 1))}'
          '${hex(d.getUint8(offset + 2))}',
      alpha: d.getUint8(offset + 3),
    );
  });

  return result;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() => dir = realFixtureDirectory('real_vector'));

  // ---------------------------------------------------------------- MBTiles

  group('a real vector MBTiles, end to end', () {
    Future<MbTilesSource> openReal() async {
      final path = p.join(dir.path, 'real.mbtiles');
      await writeRealShapedMbTiles(path);
      final source = await MbTilesSource.open(path);
      addTearDown(source.close);
      return source;
    }

    test('A. the real metadata is read as the real file writes it', () async {
      final source = await openReal();

      // tilemaker writes `format=pbf`, which is what marks it as vector.
      expect(RealArchive.metadata['format'], 'pbf');
      expect(source.content, TileContent.vector);
      expect(source.name, 'Shortbread');
      expect(source.minZoom, 0);
      expect(source.maxZoom, 14);

      // The real bounds, to six decimal places, as the file declares them.
      final bounds = source.bounds!;
      expect(bounds.west, closeTo(67.674570, 0.000001));
      expect(bounds.south, closeTo(5.896067, 0.000001));
      expect(bounds.east, closeTo(97.419890, 0.000001));
      expect(bounds.north, closeTo(35.730910, 0.000001));
    });

    test('B. the real tile is found at its real coordinate', () async {
      final source = await openReal();

      final tile = await source.tile(
        RealArchive.tileZ,
        RealArchive.tileX,
        RealArchive.tileXyzY,
      );

      expect(tile, isNotNull, reason: 'the tile the real archive holds');
      expect(tile, isNotEmpty);
    });

    test('C. TMS row numbering is converted, not assumed', () async {
      final source = await openReal();

      // The archive stores this tile in TMS row 66; XYZ calls the same tile
      // y 61. Asking for the row number directly finds nothing, which is the
      // failure that looks like a vertically mirrored map when it half works.
      expect(RealArchive.tileTmsRow, isNot(RealArchive.tileXyzY));
      expect(
        flipTmsRow(RealArchive.tileXyzY, RealArchive.tileZ),
        RealArchive.tileTmsRow,
      );

      expect(
        await source.tile(
          RealArchive.tileZ,
          RealArchive.tileX,
          RealArchive.tileTmsRow,
        ),
        isNull,
        reason: 'the TMS row is not an XYZ y',
      );
    });

    test(
      'D. the gzipped tile is inflated before anything decodes it',
      () async {
        // What the archive actually stores.
        final stored = RealArchive.gzippedTile;
        expect(stored[0], 0x1F, reason: 'the real file stores gzip');
        expect(stored[1], 0x8B);

        // Handing those bytes straight to the decoder is what used to happen,
        // and it throws — every tile, silently, behind a map that just looked
        // empty.
        expect(
          () => VectorTile.fromBytes(bytes: stored),
          throwsA(anything),
          reason: 'gzip is not protobuf',
        );

        final source = await openReal();
        final served = (await source.tile(
          RealArchive.tileZ,
          RealArchive.tileX,
          RealArchive.tileXyzY,
        ))!;

        expect(served[0], isNot(0x1F), reason: 'the reader inflates');
        expect(served.length, greaterThan(stored.length));
      },
    );

    test('E. the real MVT decodes, and holds a Shortbread layer', () async {
      final source = await openReal();
      final bytes = (await source.tile(
        RealArchive.tileZ,
        RealArchive.tileX,
        RealArchive.tileXyzY,
      ))!;

      final tile = VectorTile.fromBytes(bytes: bytes);
      final names = tile.layers.map((layer) => layer.name).toList();

      expect(names, isNotEmpty);
      // Shortbread's own names, not Protomaps' or OpenMapTiles'.
      expect(
        names.every(RealArchive.layers.contains),
        isTrue,
        reason: '$names',
      );
    });

    test('F. the real layer set is identified as Shortbread', () async {
      final source = await openReal();

      expect(source.schema, VectorSchema.shortbread);
      expect(source.vectorLayers.length, RealArchive.layers.length);
    });

    test('F2. and is NOT mistaken for Protomaps', () {
      // The regression, stated directly. Shortbread shares exactly three
      // incidental layer names with Protomaps — buildings, boundaries, pois —
      // which used to clear the two-name threshold and win outright.
      final shared = VectorSchema.protomaps.signature.intersection(
        RealArchive.layers.toSet(),
      );

      expect(shared.length, 3, reason: 'the overlap that caused this: $shared');
      expect(
        VectorSchema.identify(RealArchive.layers),
        VectorSchema.shortbread,
      );
    });

    test('G. a bundled style exists for it, and matches its layers', () async {
      final source = await openReal();
      final sheet = BundledStyles.defaultFor(source.schema);

      expect(sheet, isNotNull, reason: 'Shortbread has no bundled style');
      expect(sheet!.schema, VectorSchema.shortbread);

      // The check that would have caught the original bug at import time.
      expect(sheet.problemFor(source.schema, source.vectorLayers), isNull);

      // And the style genuinely draws layers the archive genuinely has.
      final drawn = sheet.sourceLayers.intersection(source.vectorLayers);
      expect(drawn.length, greaterThan(4), reason: 'drawn: $drawn');
    });

    test('G2. a Protomaps style is refused against it', () async {
      final source = await openReal();

      // Not silently applied. This is the state the app was shipping in.
      expect(
        BundledStyles.protomapsLight.problemFor(
          source.schema,
          source.vectorLayers,
        ),
        StyleProblem.wrongSchema,
      );
    });

    testWidgets('H. the real tile becomes visible pixels', (tester) async {
      late final MbTilesSource source;
      late final Uint8List bytes;

      await tester.runAsync(() async {
        final path = p.join(dir.path, 'real.mbtiles');
        await writeRealShapedMbTiles(path);
        source = await MbTilesSource.open(path);
        bytes = (await source.tile(
          RealArchive.tileZ,
          RealArchive.tileX,
          RealArchive.tileXyzY,
        ))!;
      });
      addTearDown(source.close);

      final sheet = BundledStyles.defaultFor(source.schema)!;
      final pixel = await centrePixel(
        tester,
        theme: sheet.buildTheme(),
        mvt: bytes,
        source: sheet.sources.first,
        zoom: RealArchive.tileZ.toDouble(),
      );

      // The acceptance criterion, in one assertion: a real archive's real
      // tile, through the real style, produces an opaque coloured pixel.
      // This tile is ocean, so it is the style's water colour.
      expect(pixel.alpha, 255);
      expect(pixel.colour, '#a8c8e8');
    });

    testWidgets('H2. and the wrong style paints nothing over it', (
      tester,
    ) async {
      late final MbTilesSource source;
      late final Uint8List bytes;

      await tester.runAsync(() async {
        final path = p.join(dir.path, 'real.mbtiles');
        await writeRealShapedMbTiles(path);
        source = await MbTilesSource.open(path);
        bytes = (await source.tile(
          RealArchive.tileZ,
          RealArchive.tileX,
          RealArchive.tileXyzY,
        ))!;
      });
      addTearDown(source.close);

      final wrong = BundledStyles.protomapsLight;
      final pixel = await centrePixel(
        tester,
        theme: wrong.buildTheme(),
        mvt: bytes,
        source: wrong.sources.first,
        zoom: RealArchive.tileZ.toDouble(),
      );

      // What the user actually saw: the style's background and nothing else.
      // Documented as a test so the difference between the two is on record.
      expect(pixel.colour, isNot('#a8c8e8'));
    });
  });

  // ---------------------------------------------------------------- PMTiles

  group('a real-shaped PMTiles', () {
    /// The shapes real writers produce, which the synthetic fixture did not:
    /// gzip internal compression, gzip tiles, and a two-level directory.
    Future<PmTilesSource> openVariant(String name) async {
      final source = await PmTilesSource.open(p.join(dir.path, name));
      addTearDown(source.close);
      return source;
    }

    test('I. gzip internal compression and gzip tiles are read', () async {
      await writeRealShapedPmTiles(p.join(dir.path, 'gz.pmtiles'));
      final source = await openVariant('gz.pmtiles');

      // The synthetic fixture was uncompressed throughout, which is legal and
      // is not what any real writer emits.
      expect(source.content, TileContent.vector);
      expect(source.schema, VectorSchema.shortbread);

      final tile = await source.tile(
        RealArchive.tileZ,
        RealArchive.tileX,
        RealArchive.tileXyzY,
      );
      expect(tile, isNotNull);
      expect(tile![0], isNot(0x1F), reason: 'served uncompressed');
    });

    test('J. a two-level directory is walked', () async {
      await writeRealShapedPmTiles(
        p.join(dir.path, 'leaves.pmtiles'),
        withLeafDirectories: true,
      );
      final source = await openVariant('leaves.pmtiles');

      // Any country-sized archive has leaf directories; the root cannot hold
      // a million entries in 16 KB.
      expect(
        await source.tile(
          RealArchive.tileZ,
          RealArchive.tileX,
          RealArchive.tileXyzY,
        ),
        isNotNull,
      );
    });

    test('K. the real MVT survives the round trip', () async {
      await writeRealShapedPmTiles(p.join(dir.path, 'gz.pmtiles'));
      final source = await openVariant('gz.pmtiles');

      final bytes = (await source.tile(
        RealArchive.tileZ,
        RealArchive.tileX,
        RealArchive.tileXyzY,
      ))!;

      final names = VectorTile.fromBytes(
        bytes: bytes,
      ).layers.map((layer) => layer.name);
      expect(names.every(RealArchive.layers.contains), isTrue);
    });

    testWidgets('L. and becomes the same pixels as the MBTiles did', (
      tester,
    ) async {
      late final PmTilesSource source;
      late final Uint8List bytes;

      await tester.runAsync(() async {
        await writeRealShapedPmTiles(p.join(dir.path, 'gz.pmtiles'));
        source = await PmTilesSource.open(p.join(dir.path, 'gz.pmtiles'));
        bytes = (await source.tile(
          RealArchive.tileZ,
          RealArchive.tileX,
          RealArchive.tileXyzY,
        ))!;
      });
      addTearDown(source.close);

      final sheet = BundledStyles.defaultFor(source.schema)!;
      final pixel = await centrePixel(
        tester,
        theme: sheet.buildTheme(),
        mvt: bytes,
        source: sheet.sources.first,
        zoom: RealArchive.tileZ.toDouble(),
      );

      // Phase 7: the two formats are one abstraction. Same tile, same style,
      // same pixel — whichever container it arrived in.
      expect(pixel.alpha, 255);
      expect(pixel.colour, '#a8c8e8');
    });
  });

  // ------------------------------------------------------- unclustered PMTiles

  /// tilemaker writes `clustered = 0`, and everything BBBike and Geofabrik
  /// publish as Shortbread PMTiles comes out of tilemaker. The reader package
  /// refuses those archives outright at open time, so the whole family was
  /// unimportable — reported, before this, as a broken header.
  ///
  /// Clustering describes the order of the *tile data section*, not how a tile
  /// is found. These tests hold that distinction in place.
  group('an unclustered archive is a readable archive', () {
    Future<PmTilesSource> openUnclustered([String name = 'unclustered']) async {
      final path = p.join(dir.path, '$name.pmtiles');
      await writeRealShapedPmTiles(path, clustered: false);
      final source = await PmTilesSource.open(path);
      addTearDown(source.close);
      return source;
    }

    test('M. it opens, instead of being called damaged', () async {
      final path = p.join(dir.path, 'unclustered.pmtiles');
      await writeRealShapedPmTiles(path, clustered: false);

      final report = await PmTilesSource.inspect(path, 1024);

      expect(report.renderability, Renderability.supported);
      expect(report.problem, isNull);
      expect(report.content, TileContent.vector);
      expect(report.schema, VectorSchema.shortbread);
    });

    test('M2. and every id still resolves to its own tile', () async {
      final source = await openUnclustered();

      // The fixture writes the two tiles' data in the opposite order to their
      // ids. A reader that walked the data section in order — which is what
      // clustering would license — hands back the other tile for both.
      final first = await source.tile(
        RealArchive.tileZ,
        RealArchive.tileX,
        RealArchive.tileXyzY,
      );
      final second = await source.tile(
        RealArchive.secondTileZ,
        RealArchive.secondTileX,
        RealArchive.secondTileY,
      );

      expect(first, isNotNull);
      expect(second, isNotNull);
      expect(first, isNot(orderedEquals(second!)));
      expect(second, orderedEquals(RealArchive.secondTile));
      expect(
        first,
        orderedEquals(gzip.decode(RealArchive.gzippedTile)),
        reason: 'the ids were swapped by the data-section ordering',
      );
    });

    test('M3. a tile it does not hold is still absent', () async {
      final source = await openUnclustered();

      // The flag is set on the header, not on the lookup: a miss must stay a
      // miss rather than becoming whatever happens to sit at that offset.
      expect(await source.tile(RealArchive.tileZ, 1, 1), isNull);
    });

    testWidgets('M4. and it draws', (tester) async {
      late final PmTilesSource source;
      late final Uint8List bytes;

      await tester.runAsync(() async {
        final path = p.join(dir.path, 'draws.pmtiles');
        await writeRealShapedPmTiles(path, clustered: false);
        source = await PmTilesSource.open(path);
        bytes = (await source.tile(
          RealArchive.tileZ,
          RealArchive.tileX,
          RealArchive.tileXyzY,
        ))!;
      });
      addTearDown(source.close);

      final sheet = BundledStyles.defaultFor(source.schema)!;
      final pixel = await centrePixel(
        tester,
        theme: sheet.buildTheme(),
        mvt: bytes,
        source: sheet.sources.first,
        zoom: RealArchive.tileZ.toDouble(),
      );

      expect(pixel.alpha, 255);
      expect(pixel.colour, '#a8c8e8');
    });

    test('M5. the flag is the only byte the shim touches', () async {
      final path = p.join(dir.path, 'raw.pmtiles');
      await writeRealShapedPmTiles(path, clustered: false);
      final raw = await File(path).readAsBytes();

      final view = OrderIndependentPmTiles.file(File(path));
      final header = await (await view.readAt(0, 16384)).toBytes();
      addTearDown(view.close);

      expect(view.wasUnclustered, isTrue);
      expect(header[0x60], 1, reason: 'the clustered flag');
      for (var i = 0; i < header.length; i++) {
        if (i == 0x60) continue;
        expect(header[i], raw[i], reason: 'byte $i was rewritten');
      }

      // Everything that is not the header arrives verbatim.
      final body = await (await view.readAt(200, 64)).toBytes();
      expect(body, orderedEquals(raw.sublist(200, 264)));
    });

    test('M6. a clustered archive is left alone', () async {
      final path = p.join(dir.path, 'clustered.pmtiles');
      await writeRealShapedPmTiles(path);

      final view = OrderIndependentPmTiles.file(File(path));
      await (await view.readAt(0, 16384)).toBytes();
      addTearDown(view.close);

      expect(view.wasUnclustered, isFalse);
    });

    test('M7. and nothing reads tiles in a way that needs clustering', () {
      // The promise the flag is set on. `PmTilesArchive.tiles()` merges
      // entries into range reads and asserts they are contiguous, which only
      // holds for a clustered archive; `tile()` resolves one entry and reads
      // exactly its bytes. If this app ever adopts the batched path, this
      // fails before a user sees a scrambled map.
      final source = File('lib/core/offline/pmtiles_source.dart')
          .readAsStringSync();

      expect(OrderIndependentPmTiles.usesOnlyRandomAccess, isTrue);
      expect(source, contains('_archive.tile('));
      expect(source, isNot(contains('_archive.tiles(')));
    });
  });

  // ------------------------------------------------ precise refusals, not "broken"

  group('an archive this build cannot read says which', () {
    test('an older PMTiles revision is named, with the way out', () async {
      await writeRealShapedPmTiles(p.join(dir.path, 'v2.pmtiles'), version: 2);

      final report = await PmTilesSource.inspect(
        p.join(dir.path, 'v2.pmtiles'),
        1024,
      );

      // Not "the header is broken". The file is intact and one command fixes
      // it, and the message says which command.
      expect(report.problem, MapProblem.pmtilesVersionTooOld);
      expect(report.problem!.message, contains('pmtiles convert'));
    });

    test('an unreadable compression is named', () async {
      await writeRealShapedPmTiles(
        p.join(dir.path, 'brotli.pmtiles'),
        internalCompression: 3,
      );

      final report = await PmTilesSource.inspect(
        p.join(dir.path, 'brotli.pmtiles'),
        1024,
      );

      expect(report.problem, MapProblem.compressionUnsupported);
      expect(report.detail, 'brotli');
    });

    test('a genuinely damaged file still reads as damaged', () {
      // The classifier must not turn every failure into a confident
      // instruction. Anything it does not recognise falls back to corrupt.
      expect(
        PmTilesSource.classifyOpenFailure(
          StateError('something went wrong at offset 4'),
        ).problem,
        MapProblem.corrupt,
      );
    });
  });

  // ------------------------------------------------------------ zoom & bounds

  group('the real archive s own coverage', () {
    test('covers its declared range and refuses outside it', () async {
      final path = p.join(dir.path, 'real.mbtiles');
      await writeRealShapedMbTiles(path);
      final source = await MbTilesSource.open(path);
      addTearDown(source.close);

      // z0-14, as the real file declares.
      expect(source.coversZoom(0), isTrue);
      expect(source.coversZoom(7), isTrue);
      expect(source.coversZoom(14), isTrue);
      expect(source.coversZoom(15), isFalse, reason: 'above the archive max');

      // Delhi and Mumbai are inside; London is not.
      final bounds = source.bounds!;
      expect(bounds.contains(const LatLng(28.61, 77.20)), isTrue);
      expect(bounds.contains(const LatLng(19.07, 72.87)), isTrue);
      expect(bounds.contains(const LatLng(51.50, -0.12)), isFalse);
    });
  });

  // ------------------------------------------------------- import -> resolve

  group('the real archive resolves all the way to a drawable config', () {
    test('an imported Shortbread map is usable and carries its style', () {
      // The registry row the importer would write for the real file.
      final map = OfflineMap(
        id: 1,
        name: 'Shortbread',
        format: OfflineMapFormat.mbtiles,
        origin: OfflineMapOrigin.imported,
        path: '/somewhere/india.mbtiles',
        sizeBytes: 1737883648,
        createdAt: DateTime(2026, 8, 18),
        bounds: GeoBounds(
          west: 67.674570,
          south: 5.896067,
          east: 97.419890,
          north: 35.730910,
        ),
        minZoom: 0,
        maxZoom: 14,
        tileFormat: 'pbf',
        content: TileContent.vector,
        schema: VectorSchema.shortbread,
      );

      // Before Shortbread was known this was `needsStyle`, or worse, silently
      // "ready" with a Protomaps style behind it.
      expect(map.isVector, isTrue);
      expect(map.needsStyle, isFalse);
      expect(map.isUsable, isTrue);
      expect(map.style?.schema, VectorSchema.shortbread);
    });

    test(
      'and the settings layer hands the map layer a vector config',
      () async {
        final settings = MapSettingsService.withStore(InMemorySettingsStore());
        await settings.load();
        await settings.setSourceMode(MapSourceMode.offline);

        settings.setOfflineMaps([
          OfflineMap(
            id: 1,
            name: 'Shortbread',
            format: OfflineMapFormat.mbtiles,
            origin: OfflineMapOrigin.imported,
            path: '/somewhere/india.mbtiles',
            sizeBytes: 1737883648,
            createdAt: DateTime(2026, 8, 18),
            bounds: GeoBounds(
              west: 67.674570,
              south: 5.896067,
              east: 97.419890,
              north: 35.730910,
            ),
            minZoom: 0,
            maxZoom: 14,
            tileFormat: 'pbf',
            content: TileContent.vector,
            schema: VectorSchema.shortbread,
          ),
        ]);

        // Somewhere inside the real bounds — Delhi.
        settings.setLocation(LatLng(28.6139, 77.2090));
        settings.setZoom(11);

        final config = settings.config;
        expect(config.isOffline, isTrue);
        expect(config.isVector, isTrue);
        expect(config.isUsable, isTrue);
        expect(config.styleSheet?.schema, VectorSchema.shortbread);

        // And outside them the app says so rather than drawing nothing in
        // silence — the failure that is indistinguishable from this bug.
        settings.setLocation(LatLng(51.5072, -0.1276));
        expect(settings.config.isUsable, isFalse);
        expect(
          settings.config.problem,
          MapProviderProblem.outsideOfflineCoverage,
        );
      },
    );
  });
}
