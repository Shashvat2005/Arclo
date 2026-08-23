import 'dart:convert';
import 'dart:io';

import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/core/offline/geo_bounds.dart';
import 'package:car_tracker/core/offline/offline_map_format.dart';
import 'package:car_tracker/core/offline/offline_map_selection.dart';
import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:car_tracker/core/offline/vector/map_style_sheet.dart';
import 'package:car_tracker/core/offline/vector/vector_schema.dart';
import 'package:car_tracker/models/offline_map.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/offline_map_service.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;

import 'support/offline_fixtures.dart';
import 'support/test_database.dart';

late Directory dir;
late MapSettingsService settings;

/// A registered vector archive, without going near the filesystem.
///
/// The readers are covered by vector_offline_test; what these tests are about
/// is what the resolver does once an archive exists.
OfflineMap vectorMap({
  int id = 1,
  String name = 'Vector',
  int minZoom = 8,
  int maxZoom = 14,
  GeoBounds? bounds,
  VectorSchema schema = VectorSchema.protomaps,
  String? styleId,
  String? styleJson,
  OfflineMapStatus status = OfflineMapStatus.ready,
}) => OfflineMap(
  id: id,
  name: name,
  format: OfflineMapFormat.pmtiles,
  origin: OfflineMapOrigin.imported,
  path: '/tmp/$name.pmtiles',
  sizeBytes: 1 << 30,
  createdAt: DateTime(2026, 8, 20),
  bounds: bounds ?? GeoBounds(west: 55.0, south: 24.8, east: 55.6, north: 25.4),
  minZoom: minZoom,
  maxZoom: maxZoom,
  tileFormat: 'mvt',
  status: status,
  content: TileContent.vector,
  schema: schema,
  styleId: styleId,
  styleJson: styleJson,
);

OfflineMap rasterMap({
  int id = 2,
  String name = 'Raster',
  int minZoom = 5,
  int maxZoom = 12,
  GeoBounds? bounds,
}) => OfflineMap(
  id: id,
  name: name,
  format: OfflineMapFormat.mbtiles,
  origin: OfflineMapOrigin.imported,
  path: '/tmp/$name.mbtiles',
  sizeBytes: 1 << 28,
  createdAt: DateTime(2026, 8, 19),
  bounds: bounds ?? GeoBounds(west: 55.0, south: 24.8, east: 55.6, north: 25.4),
  minZoom: minZoom,
  maxZoom: maxZoom,
  tileFormat: 'png',
);

/// A style document, as a user would supply one.
String styleJson({
  List<String> layers = const ['earth', 'water', 'roads'],
  Object? sprite,
  Object? glyphs,
  int version = 8,
  String background = '#f8f4f0',
}) => jsonEncode({
  'version': version,
  'name': 'Supplied',
  if (sprite != null) 'sprite': sprite,
  if (glyphs != null) 'glyphs': glyphs,
  'sources': {
    'archive': {'type': 'vector'},
  },
  'layers': [
    {
      'id': 'bg',
      'type': 'background',
      'paint': {'background-color': background},
    },
    for (final name in layers)
      {
        'id': name,
        'type': 'fill',
        'source': 'archive',
        'source-layer': name,
        'paint': {'fill-color': '#a8c8e8'},
      },
  ],
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => useIsolatedDatabase('vector_production'));

  setUp(() async {
    dir = fixtureDirectory('vector_production');
    MapStyleSheet.clearParseCache();
    settings = MapSettingsService.withStore(InMemorySettingsStore());
    await settings.load();
  });

  group('Automatic understands what a vector archive can draw', () {
    Future<void> withMapTiler() async {
      await settings.setKind(MapProviderKind.maptiler);
      await settings.setMapTilerKey('a-key');
    }

    test(
      'a covering vector archive is drawn rather than the network',
      () async {
        await withMapTiler();
        settings.setOfflineMaps([vectorMap()]);
        settings.setLocation(LatLng(25.2, 55.3));
        settings.setZoom(11);

        // Offline-first, exactly as for raster: an archive the user went and
        // imported beats a request that has not been made yet.
        expect(settings.config.isOffline, isTrue);
        expect(settings.config.isVector, isTrue);
        expect(settings.config.styleSheet, isNotNull);
      },
    );

    test(
      'zooming out past the archive floor hands over to the network',
      () async {
        await withMapTiler();
        settings.setOfflineMaps([vectorMap(minZoom: 8)]);
        settings.setLocation(LatLng(25.2, 55.3));

        settings.setZoom(8);
        expect(settings.config.isOffline, isTrue);

        // Below the floor the vector renderer returns an empty tile — there is
        // no per-tile network fallback the way there is for raster — so the
        // whole world would be blank. Automatic swaps the basemap instead.
        settings.setZoom(3);
        expect(settings.isBelowVectorFloor, isTrue);
        expect(settings.config.isOffline, isFalse);
        expect(settings.config.kind, MapProviderKind.maptiler);

        settings.setZoom(9);
        expect(settings.config.isOffline, isTrue);
      },
    );

    test('zooming in past the archive ceiling stays on the archive', () async {
      await withMapTiler();
      settings.setOfflineMaps([vectorMap(maxZoom: 14)]);
      settings.setLocation(LatLng(25.2, 55.3));
      settings.setZoom(17);

      // Deliberately not symmetrical with the floor. Past its deepest zoom
      // the renderer re-draws the deepest tile's geometry at a larger scale,
      // which stays sharp — unlike a stretched raster tile — so swapping the
      // basemap mid-pinch would make the map worse, not better.
      expect(settings.isBelowVectorFloor, isFalse);
      expect(settings.config.isOffline, isTrue);
      expect(settings.config.isVector, isTrue);
    });

    test('a raster archive keeps its per-tile fallback instead', () async {
      await withMapTiler();
      settings.setOfflineMaps([rasterMap(minZoom: 5)]);
      settings.setLocation(LatLng(25.2, 55.3));
      settings.setZoom(3);

      // The raster path solves the same problem a level down: the layer stays,
      // and the tiles the archive does not hold are fetched.
      expect(settings.config.isOffline, isTrue);
      expect(settings.offlineHasNetworkFallback, isTrue);
      expect(settings.minNativeZoom, 0);
    });

    test('Offline-only never reaches for the network, floor or not', () async {
      await withMapTiler();
      await settings.setSourceMode(MapSourceMode.offline);
      settings.setOfflineMaps([vectorMap(minZoom: 8)]);
      settings.setLocation(LatLng(25.2, 55.3));
      settings.setZoom(2);

      // A mode whose whole promise is "never uses data" keeps it.
      expect(settings.isBelowVectorFloor, isFalse);
      expect(settings.config.isOffline, isTrue);
      expect(settings.offlineHasNetworkFallback, isFalse);
    });
  });

  group('several archives at once', () {
    test('the right one is chosen for where the map is looking', () {
      final india = vectorMap(
        id: 1,
        name: 'India',
        bounds: GeoBounds(west: 68, south: 8, east: 97, north: 36),
        minZoom: 4,
        maxZoom: 14,
      );
      final dubai = rasterMap(
        id: 2,
        name: 'Dubai',
        bounds: GeoBounds(west: 55.0, south: 24.8, east: 55.6, north: 25.4),
      );
      final oman = vectorMap(
        id: 3,
        name: 'Oman',
        bounds: GeoBounds(west: 52, south: 16, east: 60, north: 26.5),
      );

      final maps = [india, dubai, oman];

      // Delhi: only India covers it.
      expect(
        OfflineMapSelection.choose(
          maps: maps,
          location: LatLng(28.6, 77.2),
          zoom: 10,
        )?.name,
        'India',
      );

      // Dubai: three archives could, and the most specific wins.
      expect(
        OfflineMapSelection.choose(
          maps: maps,
          location: LatLng(25.2, 55.3),
          zoom: 10,
        )?.name,
        'Dubai',
      );

      // Salalah: Oman only. Raster and vector compete on the same terms —
      // coverage and zoom — rather than one kind outranking the other.
      expect(
        OfflineMapSelection.choose(
          maps: maps,
          location: LatLng(17.0, 54.1),
          zoom: 10,
        )?.name,
        'Oman',
      );
    });

    test('a pinned vector map is never swapped for another archive', () async {
      settings.setOfflineMaps([
        // A regional vector archive that also reaches Dubai, and a raster
        // city archive that is the more specific of the two.
        vectorMap(
          id: 1,
          name: 'Gulf',
          bounds: GeoBounds(west: 40, south: 8, east: 97, north: 36),
        ),
        rasterMap(id: 2, name: 'Dubai'),
      ]);
      settings.setLocation(LatLng(25.2, 55.3));
      settings.setZoom(11);
      await settings.setPreferredOfflineMap(1);

      // Both cover here and Dubai is the more specific, but the user chose.
      expect(settings.activeOfflineMap?.name, 'Gulf');

      await settings.setPreferredOfflineMap(null);
      expect(settings.activeOfflineMap?.name, 'Dubai');
    });
  });

  group('a style is validated before it is trusted', () {
    test('remote sprites and glyphs are refused in every spelling', () {
      final remote = <String, ({Object? sprite, Object? glyphs})>{
        'a plain https sprite': (
          sprite: 'https://example.com/sprite',
          glyphs: null,
        ),
        'a plain http glyphs url': (
          sprite: null,
          glyphs: 'http://example.com/{range}.pbf',
        ),
        'a protocol-relative sprite': (
          sprite: '//cdn.example.com/sprite',
          glyphs: null,
        ),
        'the MapLibre list form': (
          sprite: [
            {'id': 'default', 'url': 'https://example.com/sprite'},
          ],
          glyphs: null,
        ),
      };

      remote.forEach((description, extra) {
        final (sheet, problem) = MapStyleSheet.fromJson(
          styleJson(sprite: extra.sprite, glyphs: extra.glyphs),
          id: 'x',
        );

        expect(sheet, isNull, reason: description);
        expect(problem, StyleProblem.needsNetwork, reason: description);
      });
    });

    test('a local sprite path is not a network dependency', () {
      final (sheet, problem) = MapStyleSheet.fromJson(
        styleJson(sprite: 'sprites/basemap', glyphs: 'fonts/{range}.pbf'),
        id: 'x',
      );

      // Relative paths point inside whatever the style shipped with. Refusing
      // them would reject the styles most likely to be genuinely offline.
      expect(problem, isNull);
      expect(sheet, isNotNull);
    });

    test('a version this app cannot read is named as such', () {
      final (sheet, problem) = MapStyleSheet.fromJson(
        styleJson(version: 7),
        id: 'x',
      );

      expect(sheet, isNull);
      // Not "not a style": it is one, and saying so sends the user to convert
      // it rather than to find a different file.
      expect(problem, StyleProblem.unsupportedVersion);
    });

    test('a style naming none of the archive s layers is refused', () {
      final (sheet, _) = MapStyleSheet.fromJson(
        styleJson(layers: ['transportation', 'building', 'landcover']),
        id: 'x',
      );

      // An OpenMapTiles style over a Protomaps archive: every source-layer it
      // asks for is absent, so it would draw a background and nothing else.
      expect(
        sheet!.problemFor(VectorSchema.protomaps, {'earth', 'water', 'roads'}),
        StyleProblem.wrongSchema,
      );
    });
  });

  group('a style document is parsed once, not once a frame', () {
    test('the same document comes back as the same sheet', () {
      final json = styleJson();

      final (first, _) = MapStyleSheet.parseCached(json, id: 'custom-1');
      final (second, _) = MapStyleSheet.parseCached(json, id: 'custom-1');

      // Identity, not equality: the point is that the second call did not
      // decode anything.
      expect(identical(first, second), isTrue);
    });

    test('editing the document produces a new sheet', () {
      final map = vectorMap(styleJson: styleJson(background: '#f8f4f0'));
      final edited = map.copyWith(styleJson: styleJson(background: '#0e2438'));

      final light = map.style!;
      final dark = edited.style!;

      // The id carries a hash of the document, so the tile layer — which
      // holds its parsed theme against the sheet id — rebuilds the theme
      // rather than drawing the style the user just replaced.
      expect(light.id, isNot(dark.id));
      expect(light.surface, MapSurface.light);
      expect(dark.surface, MapSurface.dark);
    });

    test('resolving the config repeatedly costs one parse', () {
      settings.setOfflineMaps([vectorMap(styleJson: styleJson())]);
      settings.setLocation(LatLng(25.2, 55.3));
      settings.setZoom(11);

      // What a frame actually does: several widgets each read `config`.
      final sheets = [for (var i = 0; i < 20; i++) settings.config.styleSheet];

      expect(sheets.every((sheet) => identical(sheet, sheets.first)), isTrue);
    });
  });

  group('an archive that goes wrong is reported, not drawn', () {
    test('a vector archive with no compatible style is not usable', () {
      final map = vectorMap(schema: VectorSchema.unknown);

      // Custom schema, no bundled style, none supplied. Geometry with no
      // appearance is genuinely nothing to draw.
      expect(map.isUsable, isFalse);
      expect(map.needsStyle, isTrue);

      settings.setOfflineMaps([map]);
      settings.setLocation(LatLng(25.2, 55.3));

      expect(
        settings.offlineConfig.problem,
        MapProviderProblem.offlineMapNeedsStyle,
      );
      // The message the user is shown says which of the two problems it is.
      expect(
        settings.offlineConfig.problem!.message,
        contains('needs a style'),
      );
    });

    test('a missing file is never presented as healthy', () {
      final map = vectorMap(status: OfflineMapStatus.missing);

      expect(map.isUsable, isFalse);
      expect(map.status.message, isNotEmpty);
      expect(
        OfflineMapSelection.choose(
          maps: [map],
          location: LatLng(25.2, 55.3),
          zoom: 11,
        ),
        isNull,
      );
    });

    test('a truncated vector archive is refused at import', () async {
      final path = p.join(dir.path, 'broken.pmtiles');
      await writeVectorPmTiles(path);

      final file = File(path);
      final bytes = await file.readAsBytes();
      // Header intact, body cut away: the file still identifies as PMTiles,
      // which is what makes this a test of the reader rather than the sniffer.
      await file.writeAsBytes(bytes.sublist(0, 90));

      final service = OfflineMapService.forTesting();
      final candidate = await service.inspect(path);

      expect(candidate.report.format, OfflineMapFormat.pmtiles);
      expect(candidate.canImport, isFalse);
      expect(candidate.report.problem, isNotNull);
    });

    test(
      'a vector archive declaring no layers is imported, not guessed at',
      () async {
        final path = p.join(dir.path, 'bare.mbtiles');
        await writeVectorMbTiles(path, declareLayers: false);

        final service = OfflineMapService.forTesting();
        final candidate = await service.inspect(path);

        // Legal, and common in hand-built archives. The honest answer is an
        // unknown schema and a request for a style, not a guessed one.
        expect(candidate.report.content, TileContent.vector);
        expect(candidate.report.schema, VectorSchema.unknown);
        expect(candidate.report.vectorLayers, isEmpty);
      },
    );
  });

  group('the controls stay legible over whatever is drawn', () {
    test('a vector archive reports the surface its style paints', () {
      for (final (styleId, expected) in const [
        ('protomaps-light', MapSurface.light),
        ('protomaps-dark', MapSurface.dark),
        ('openmaptiles-light', MapSurface.light),
        ('openmaptiles-dark', MapSurface.dark),
      ]) {
        final schema = styleId.startsWith('protomaps')
            ? VectorSchema.protomaps
            : VectorSchema.openMapTiles;

        settings.setOfflineMaps([vectorMap(schema: schema, styleId: styleId)]);
        settings.setLocation(LatLng(25.2, 55.3));
        settings.setZoom(11);

        // The one offline case where the app knows exactly what is on screen,
        // because it chose the colours. A raster archive has to hedge with
        // imagery; a vector one does not.
        expect(settings.config.surface, expected, reason: styleId);

        final palette = MapControlPalette.forSurface(settings.config.surface!);
        expect(palette.background.a, greaterThan(0.5), reason: styleId);
        expect(palette.foreground, isNot(palette.background), reason: styleId);
      }
    });

    test('a raster archive still hedges, because it cannot know', () {
      settings.setOfflineMaps([rasterMap()]);
      settings.setLocation(LatLng(25.2, 55.3));
      settings.setZoom(11);

      // Street map, topographic sheet or aerial mosaic — the app has no way
      // to tell, and imagery is the treatment readable over all three.
      expect(settings.config.surface, MapSurface.imagery);
    });

    test('an unusable config hands the controls back to the theme', () {
      settings.setOfflineMaps(const []);
      settings.setLocation(LatLng(25.2, 55.3));

      // Null rather than a guess: there is no map under the controls, so the
      // app's own background is what they sit on.
      expect(settings.offlineConfig.surface, isNull);
    });
  });
}
