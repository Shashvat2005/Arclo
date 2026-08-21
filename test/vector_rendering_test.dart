import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/core/offline/mbtiles_source.dart';
import 'package:car_tracker/core/offline/vector/map_style_sheet.dart';
import 'package:car_tracker/core/offline/vector/vector_schema.dart';
import 'package:car_tracker/database/dao/offline_map_dao.dart';
import 'package:car_tracker/models/offline_map.dart';
import 'package:car_tracker/screens/shared/app_tile_layer.dart';
import 'package:car_tracker/screens/shared/local_vector_tile_provider.dart';
import 'package:car_tracker/screens/shared/offline_tile_provider.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/offline_map_service.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_tile/vector_tile.dart' show VectorTile;
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as vtr;

import 'support/offline_fixtures.dart';
import 'support/test_database.dart';

late Directory dir;

/// Rasterises one MVT tile through a style and reports the centre pixel.
///
/// The question a parser test cannot answer: does geometry plus a style
/// actually become a coloured picture? Everything else in the vector path is
/// plumbing around this.
///
/// Every step runs inside [WidgetTester.runAsync], because rasterising and
/// reading back pixels are real engine calls that a widget test's fake clock
/// never advances.
Future<({String colour, int alpha})> renderCentrePixel(
  WidgetTester tester, {
  required vtr.Theme theme,
  required Uint8List mvt,
  required String source,
  double zoom = 12,
  int size = 64,
}) async {
  late final ({String colour, int alpha}) result;

  await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    // Scaled so the tile's extent fills the picture.
    canvas.scale(size / 256);

    // The renderer works on its own tile model, built from the decoded MVT
    // against the theme so only the layers the style asks for are prepared.
    final tile = VectorTile.fromBytes(bytes: mvt);
    final model = vtr.TileFactory(theme, const vtr.Logger.noop()).create(tile);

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

    final offset = ((size ~/ 2) * size + size ~/ 2) * 4;
    String hex(int v) => v.toRadixString(16).padLeft(2, '0');

    result = (
      colour:
          '#${hex(data!.getUint8(offset))}'
          '${hex(data.getUint8(offset + 1))}'
          '${hex(data.getUint8(offset + 2))}',
      alpha: data.getUint8(offset + 3),
    );
  });

  return result;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => useIsolatedDatabase('vector_rendering'));
  setUp(() => dir = fixtureDirectory('vector_rendering'));

  group('geometry and a style become pixels', () {
    testWidgets('a Protomaps water polygon is painted in water blue', (
      tester,
    ) async {
      final pixel = await renderCentrePixel(
        tester,
        theme: BundledStyles.protomapsLight.buildTheme(),
        mvt: mvtBytes(layers: ['water']),
        source: 'protomaps',
      );

      // The exact colour the light style declares for water. Anything else
      // means the style, the schema or the geometry did not line up — and a
      // parser test would have passed regardless.
      expect(pixel.colour, '#a8c8e8');
      expect(pixel.alpha, 255);
    });

    testWidgets('the dark style paints the same polygon differently', (
      tester,
    ) async {
      final pixel = await renderCentrePixel(
        tester,
        theme: BundledStyles.protomapsDark.buildTheme(),
        mvt: mvtBytes(layers: ['water']),
        source: 'protomaps',
      );

      expect(pixel.colour, '#0e2438');
    });

    testWidgets('OpenMapTiles geometry draws with the OpenMapTiles style', (
      tester,
    ) async {
      final pixel = await renderCentrePixel(
        tester,
        theme: BundledStyles.openMapTilesLight.buildTheme(),
        mvt: mvtBytes(layers: ['water']),
        source: 'openmaptiles',
      );

      expect(pixel.colour, '#a8c8e8');
    });

    testWidgets('a style for the wrong schema paints nothing at all', (
      tester,
    ) async {
      // Protomaps geometry — layer `earth` — under an OpenMapTiles style,
      // which asks only for `landcover`, `water`, `transportation`…
      final pixel = await renderCentrePixel(
        tester,
        theme: BundledStyles.openMapTilesLight.buildTheme(),
        mvt: mvtBytes(layers: ['earth']),
        source: 'openmaptiles',
      );

      // The style's own background, and nothing else: the `earth` polygon is
      // there in the tile and no layer in this style asks for it. A flat
      // rectangle where a map should be, with no error raised anywhere — the
      // exact silent failure the schema check exists to prevent.
      expect(pixel.colour, '#f8f4f0');
      expect(pixel.colour, isNot('#a8c8e8'), reason: 'no water was drawn');
    });
  });

  group('the local provider feeds the renderer from a file', () {
    test('MVT bytes reach the provider by coordinate', () async {
      final path = p.join(dir.path, 'local.mbtiles');
      await writeVectorMbTiles(path, tiles: const [(8, 100, 60)]);

      final source = await MbTilesSource.open(path);
      addTearDown(source.close);

      final provider = LocalVectorTileProvider(source);
      final bytes = await provider.provide(TileIdentity(8, 100, 60));

      expect(bytes, isNotEmpty);
      expect(VectorTile.fromBytes(bytes: bytes).layers, isNotEmpty);
      expect(provider.minimumZoom, 8);
      expect(provider.maximumZoom, 12);
    });

    test('a hole is a non-retryable miss, not a crash', () async {
      final path = p.join(dir.path, 'sparse.mbtiles');
      await writeVectorMbTiles(path, tiles: const [(8, 100, 60)]);

      final source = await MbTilesSource.open(path);
      addTearDown(source.close);

      final provider = LocalVectorTileProvider(source);

      await expectLater(
        provider.provide(TileIdentity(8, 999, 999)),
        throwsA(
          isA<ProviderException>().having(
            (e) => e.retryable,
            'retryable',
            Retryable.none,
          ),
        ),
      );
    });
  });

  group('a vector basemap inside a real FlutterMap', () {
    testWidgets('renders under the route, the marker and the stop pins', (
      tester,
    ) async {
      final storage = fixtureDirectory('vector_map_storage');
      final incoming = fixtureDirectory('vector_map_incoming');
      final path = p.join(incoming.path, 'city.mbtiles');

      late final OfflineMapService offline;
      late final MapSettingsService settings;
      late final OfflineMap map;

      await tester.runAsync(() async {
        await writeVectorMbTiles(
          path,
          layers: const ['earth', 'water', 'roads', 'places'],
          bounds: '55.0,24.8,55.6,25.4',
          minZoom: 8,
          maxZoom: 14,
          tiles: const [(12, 2412, 1622)],
        );

        offline = OfflineMapService.forTesting(
          dao: OfflineMapDao(),
          storage: storage,
        );
        await offline.load();
        map = (await offline.import(await offline.inspect(path)))!;
        await offline.openSource(map);

        settings = MapSettingsService.withStore(InMemorySettingsStore());
        await settings.load();
        await settings.setSourceMode(MapSourceMode.offline);
        settings.setOfflineMaps(offline.maps);
        settings.setLocation(LatLng(25.2, 55.3));
      });

      addTearDown(() => tester.runAsync(() => offline.delete(map.id!)));

      // The archive was recognised as vector and given a style, without the
      // user choosing anything.
      expect(map.isVector, isTrue);
      expect(map.schema, VectorSchema.protomaps);
      expect(settings.config.isVector, isTrue);
      expect(settings.config.styleSheet!.id, 'protomaps-light');

      tester.view.physicalSize = const Size(390 * 3, 700 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final route = [LatLng(25.19, 55.29), LatLng(25.21, 55.31)];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FlutterMap(
              options: MapOptions(
                initialCenter: LatLng(25.2, 55.3),
                initialZoom: 12,
                initialRotation: 35,
              ),
              children: [
                AppTileLayer(settings: settings, offline: offline),
                PolylineLayer(
                  polylines: [Polyline(points: route, strokeWidth: 4)],
                ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: LatLng(25.2, 55.3),
                      child: const Icon(Icons.navigation),
                    ),
                    Marker(
                      point: LatLng(25.19, 55.29),
                      child: const Icon(Icons.pause_circle),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );

      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // flutter_map is still the owner: the vector basemap is one child among
      // the route and the pins, and the camera — including a 35° rotation —
      // belongs to FlutterMap exactly as it does for a raster map.
      expect(find.byType(VectorTileLayer), findsOneWidget);
      expect(find.byType(PolylineLayer), findsOneWidget);
      expect(find.byType(Icon), findsNWidgets(2));
      expect(tester.takeException(), isNull);

      final camera = tester.widget<FlutterMap>(find.byType(FlutterMap));
      expect(camera.options.initialRotation, 35);

      // The raster path was not taken. `vector_map_tiles` does build a
      // flutter_map `TileLayer` of its own — it rasterises vector tiles
      // through flutter_map's tile machinery, which is why the camera and
      // gestures keep behaving identically — but it is that layer, not ours.
      final tileLayer = tester.widget<TileLayer>(find.byType(TileLayer));
      expect(tileLayer.tileProvider, isNot(isA<OfflineTileProvider>()));
      expect(
        (tileLayer.key as ValueKey).value.toString(),
        contains('VectorTileLayer'),
      );

      // The vector layer schedules a delayed pass of its own; letting it fire
      // keeps the pending-timer check from failing the test on teardown.
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('a vector archive with no usable style is not drawn', (
      tester,
    ) async {
      final storage = fixtureDirectory('vector_nostyle_storage');
      final incoming = fixtureDirectory('vector_nostyle_incoming');
      final path = p.join(incoming.path, 'odd.mbtiles');

      late final OfflineMapService offline;
      late final MapSettingsService settings;
      late final OfflineMap map;

      await tester.runAsync(() async {
        // A perfectly good archive whose layers match no schema the app
        // knows, so no bundled style can draw it.
        await writeVectorMbTiles(
          path,
          layers: const ['my_roads', 'my_rivers'],
          bounds: '55.0,24.8,55.6,25.4',
        );

        offline = OfflineMapService.forTesting(
          dao: OfflineMapDao(),
          storage: storage,
        );
        await offline.load();
        map = (await offline.import(await offline.inspect(path)))!;

        settings = MapSettingsService.withStore(InMemorySettingsStore());
        await settings.load();
        await settings.setSourceMode(MapSourceMode.offline);
        settings.setOfflineMaps(offline.maps);
        settings.setLocation(LatLng(25.2, 55.3));
      });

      addTearDown(() => tester.runAsync(() => offline.delete(map.id!)));

      expect(map.schema, VectorSchema.unknown);
      expect(map.needsStyle, isTrue);
      expect(map.isUsable, isFalse);

      // Named rather than blamed, and specific enough to act on.
      expect(settings.config.isUsable, isFalse);
      expect(settings.config.problem, MapProviderProblem.offlineMapNeedsStyle);
    });
  });
}
