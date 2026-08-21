import 'dart:io';

import 'package:car_tracker/core/offline/mbtiles_source.dart';
import 'package:car_tracker/core/offline/offline_map_format.dart';
import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:car_tracker/core/offline/pmtiles_source.dart';
import 'package:car_tracker/core/offline/map_file_inspector.dart';
import 'package:car_tracker/core/offline/vector/map_style_sheet.dart';
import 'package:car_tracker/core/offline/vector/vector_schema.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vector_tile/vector_tile.dart';

import 'support/offline_fixtures.dart';
import 'support/test_database.dart';

late Directory dir;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => useIsolatedDatabase('vector_offline'));
  setUp(() => dir = fixtureDirectory('vector_offline'));

  group('raster and vector are told apart by content, not by name', () {
    test('a pbf MBTiles opens as vector', () async {
      final path = p.join(dir.path, 'v.mbtiles');
      await writeVectorMbTiles(path);

      final source = await MbTilesSource.open(path);
      addTearDown(source.close);

      expect(source.content, TileContent.vector);
      expect(source.tileFormat, 'pbf');
      expect(source.format, OfflineMapFormat.mbtiles);
    });

    test('a png MBTiles still opens as raster', () async {
      final path = p.join(dir.path, 'r.mbtiles');
      await writeMbTiles(path);

      final source = await MbTilesSource.open(path);
      addTearDown(source.close);

      // The behaviour every existing raster archive depends on.
      expect(source.content, TileContent.raster);
      expect(source.vectorLayers, isEmpty);
      expect(source.schema, VectorSchema.unknown);
    });

    test('an mvt PMTiles opens as vector', () async {
      final path = p.join(dir.path, 'v.pmtiles');
      await writeVectorPmTiles(path);

      final source = await PmTilesSource.open(path);
      addTearDown(source.close);

      expect(source.content, TileContent.vector);
      expect(source.tileFormat, 'mvt');
    });

    test('the extension is never consulted', () async {
      // A vector archive with a name that says raster, and the reverse.
      final lying = p.join(dir.path, 'definitely-a-photo.png');
      await writeVectorMbTiles(lying);

      final format = await MapFileInspector.detect(File(lying));
      expect(format, OfflineMapFormat.mbtiles);

      final source = await MbTilesSource.open(lying);
      addTearDown(source.close);
      expect(source.content, TileContent.vector);
    });

    test('MVT bytes come back decodable', () async {
      final path = p.join(dir.path, 'decode.mbtiles');
      await writeVectorMbTiles(path, tiles: const [(8, 100, 60)]);

      final source = await MbTilesSource.open(path);
      addTearDown(source.close);

      final bytes = await source.tile(8, 100, 60);
      expect(bytes, isNotNull);

      // Decoded with the same library the renderer uses. Proves the archive
      // carries real geometry rather than bytes that merely move.
      final tile = VectorTile.fromBytes(bytes: bytes!);
      expect(tile.layers.map((l) => l.name), contains('water'));
      expect(tile.layers.first.features, isNotEmpty);
    });
  });

  group('schema identification', () {
    test('Protomaps layers are recognised', () async {
      final path = p.join(dir.path, 'pm.mbtiles');
      await writeVectorMbTiles(
        path,
        layers: const ['earth', 'water', 'roads', 'places', 'buildings'],
      );

      final source = await MbTilesSource.open(path);
      addTearDown(source.close);

      expect(source.schema, VectorSchema.protomaps);
      expect(source.vectorLayers, contains('earth'));
    });

    test('OpenMapTiles layers are recognised', () async {
      final path = p.join(dir.path, 'omt.mbtiles');
      await writeVectorMbTiles(
        path,
        layers: const ['water', 'transportation', 'building', 'place'],
      );

      final source = await MbTilesSource.open(path);
      addTearDown(source.close);

      expect(source.schema, VectorSchema.openMapTiles);
    });

    test('a single shared layer name is not enough to guess', () {
      // `water` belongs to both schemas. Guessing from it would hand the
      // archive a style that draws one blue rectangle and nothing else.
      expect(VectorSchema.identify(['water']), VectorSchema.unknown);
      expect(VectorSchema.identify([]), VectorSchema.unknown);
    });

    test('an archive declaring nothing has an unknown schema', () async {
      final path = p.join(dir.path, 'bare.mbtiles');
      await writeVectorMbTiles(path, declareLayers: false);

      final source = await MbTilesSource.open(path);
      addTearDown(source.close);

      expect(source.vectorLayers, isEmpty);
      expect(source.schema, VectorSchema.unknown);
    });

    test('PMTiles reads its layers from the metadata document', () async {
      final path = p.join(dir.path, 'pm.pmtiles');
      await writeVectorPmTiles(
        path,
        layers: const ['water', 'transportation', 'building', 'place'],
      );

      final source = await PmTilesSource.open(path);
      addTearDown(source.close);

      expect(source.schema, VectorSchema.openMapTiles);
    });
  });

  group('large archives are read a tile at a time', () {
    test('one tile is found in an archive holding thousands', () async {
      final path = p.join(dir.path, 'big.mbtiles');

      // Every tile at z12 across a wide strip: enough rows that a reader
      // which materialised them all would be obvious.
      final tiles = <(int, int, int)>[
        for (var x = 2400; x < 2500; x++)
          for (var y = 1600; y < 1640; y++) (12, x, y),
      ];

      await writeVectorMbTiles(path, minZoom: 12, maxZoom: 12, tiles: tiles);

      final size = await File(path).length();
      expect(size, greaterThan(900 * 1024), reason: 'should be a real file');

      final source = await MbTilesSource.open(path);
      addTearDown(source.close);

      // Opening reads a header and a metadata table, whatever the archive
      // holds. A 4 GB map costs one file handle.
      expect(source.content, TileContent.vector);

      final middle = await source.tile(12, 2450, 1620);
      expect(middle, isNotNull);
      expect(await source.tile(12, 9999, 9999), isNull);
    });

    test('neither reader ever slurps the archive', () async {
      // The rule that keeps a multi-gigabyte map from becoming a
      // multi-gigabyte allocation. Structural because the alternative is
      // measuring peak memory, which no test harness reports reliably.
      for (final path in const [
        'lib/core/offline/mbtiles_source.dart',
        'lib/core/offline/pmtiles_source.dart',
        'lib/screens/shared/local_vector_tile_provider.dart',
        'lib/screens/shared/offline_tile_provider.dart',
      ]) {
        final source = await File(path).readAsString();

        for (final forbidden in const [
          'readAsBytes',
          'readAsBytesSync',
          'readAsString',
        ]) {
          expect(
            source,
            isNot(contains(forbidden)),
            reason: '$path must read by range, never whole',
          );
        }
      }
    });

    test('the importer streams rather than reading into memory', () async {
      final service = await File(
        'lib/services/offline_map_service.dart',
      ).readAsString();

      // A call, not the word — the file explains in a comment why it does
      // not do this, and that sentence is worth keeping.
      expect(service, isNot(contains('.readAsBytes(')));
      expect(service, contains('openRead()'));
    });
  });

  group('styles', () {
    test('every bundled style parses as a renderer theme', () {
      for (final style in BundledStyles.all) {
        final theme = style.buildTheme();
        expect(theme.layers, isNotEmpty, reason: '${style.id} drew nothing');
      }
    });

    test('a schema is offered only styles written for it', () {
      final protomaps = BundledStyles.forSchema(VectorSchema.protomaps);
      expect(protomaps.map((s) => s.id), ['protomaps-light', 'protomaps-dark']);

      // Nothing for a schema no bundled style understands. Offering one would
      // draw an empty map with no explanation.
      expect(BundledStyles.forSchema(VectorSchema.unknown), isEmpty);
      expect(BundledStyles.defaultFor(VectorSchema.unknown), isNull);
    });

    test('a style for the wrong schema is refused, not attempted', () {
      final problem = BundledStyles.openMapTilesLight.problemFor(
        VectorSchema.protomaps,
        const {'earth', 'water', 'roads'},
      );

      expect(problem, StyleProblem.wrongSchema);
      expect(
        BundledStyles.protomapsLight.problemFor(VectorSchema.protomaps, const {
          'earth',
          'water',
        }),
        isNull,
      );
    });

    test('a custom style is matched against the archive it will draw', () {
      final (sheet, problem) = MapStyleSheet.fromJson('''
        {"version": 8, "name": "Mine", "layers": [
          {"id": "w", "type": "fill", "source": "s", "source-layer": "water",
           "paint": {"fill-color": "#0000ff"}}
        ]}
        ''', id: 'custom');

      expect(problem, isNull);
      expect(sheet!.label, 'Mine');

      // Names a layer the archive has: allowed, schema or no schema.
      expect(sheet.problemFor(VectorSchema.unknown, const {'water'}), isNull);

      // Names nothing the archive has: it would draw an empty map.
      expect(
        sheet.problemFor(VectorSchema.unknown, const {'earth', 'roads'}),
        StyleProblem.wrongSchema,
      );
    });

    test('a style is validated rather than trusted', () {
      expect(
        MapStyleSheet.fromJson('not json', id: 'x').$2,
        StyleProblem.notAStyle,
      );
      expect(
        MapStyleSheet.fromJson('{"version": 8}', id: 'x').$2,
        StyleProblem.notAStyle,
      );
      expect(
        MapStyleSheet.fromJson('{"version": 7, "layers": []}', id: 'x').$2,
        StyleProblem.unsupportedVersion,
      );

      // Would work on the desk of whoever wrote it, and fail in a tunnel.
      expect(
        MapStyleSheet.fromJson(
          '{"version": 8, "layers": [], "glyphs": "https://x/{fontstack}"}',
          id: 'x',
        ).$2,
        StyleProblem.needsNetwork,
      );
    });

    test('a custom style declares its own surface for the controls', () {
      final (dark, _) = MapStyleSheet.fromJson(
        '{"version": 8, "layers": [{"id":"bg","type":"background",'
        '"paint":{"background-color":"#101418"}}]}',
        id: 'd',
      );
      final (light, _) = MapStyleSheet.fromJson(
        '{"version": 8, "layers": [{"id":"bg","type":"background",'
        '"paint":{"background-color":"#f8f4f0"}}]}',
        id: 'l',
      );

      // The contrast system asks the config what the map looks like; it never
      // learns that a vector renderer exists.
      expect(dark!.surface.name, 'dark');
      expect(light!.surface.name, 'light');
    });
  });
}
