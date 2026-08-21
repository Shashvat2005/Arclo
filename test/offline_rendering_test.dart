import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:car_tracker/core/offline/map_file_inspector.dart';
import 'package:car_tracker/core/offline/mbtiles_source.dart';
import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:car_tracker/core/offline/pmtiles_source.dart';
import 'package:car_tracker/database/dao/offline_map_dao.dart';
import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/models/offline_map.dart';
import 'package:car_tracker/screens/shared/app_tile_layer.dart';
import 'package:car_tracker/screens/shared/offline_tile_provider.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/offline_map_service.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;

import 'support/offline_fixtures.dart';
import 'support/test_database.dart';

/// What actually reaches flutter_map.
///
/// The readers already had unit tests against real archives, and they passed
/// while the layer above them could not have drawn a thing: the tile provider
/// was never resolved in a test, so nothing checked that archive bytes ever
/// became a decoded image. These tests run the whole path — file, source,
/// provider, image — and assert on the pixels that come out the far end.
late Directory dir;

/// Resolves [provider] the way flutter_map does, and returns the image.
///
/// Real decoding, so it has to happen outside the fake clock.
Future<ui.Image?> resolveTile(
  WidgetTester tester,
  ImageProvider provider,
) async {
  ui.Image? result;

  await tester.runAsync(() async {
    final completer = Completer<ui.Image?>();
    final stream = provider.resolve(ImageConfiguration.empty);

    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        stream.removeListener(listener);
        if (!completer.isCompleted) completer.complete(info.image);
      },
      onError: (_, _) {
        stream.removeListener(listener);
        if (!completer.isCompleted) completer.complete(null);
      },
    );

    stream.addListener(listener);
    result = await completer.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () => null,
    );
  });

  return result;
}

/// A stand-in for the network, so a fallback can be observed without one.
class _StubNetwork extends TileProvider {
  _StubNetwork(this.bytes);

  final Uint8List? bytes;
  final List<TileCoordinates> requested = [];

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    requested.add(coordinates);
    final data = bytes;
    if (data == null) return const _FailingImage();
    return MemoryImage(data);
  }
}

class _FailingImage extends ImageProvider<_FailingImage> {
  const _FailingImage();

  @override
  Future<_FailingImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_FailingImage key, ImageDecoderCallback _) {
    return OneFrameImageStreamCompleter(
      Future<ImageInfo>.error(StateError('no network')),
    );
  }
}

/// The layer options a provider is asked with. Only the template is read.
final _options = TileLayer(
  urlTemplate: 'https://example.invalid/{z}/{x}/{y}.png',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // MbTilesSource opens through the global sqflite factory, so the readers
  // are exercised exactly as the app exercises them.
  setUpAll(() => useIsolatedDatabase('offline_rendering'));

  setUp(() => dir = fixtureDirectory('offline_rendering'));

  group('MBTiles serves what flutter_map asks for', () {
    test('a stored tile comes back byte for byte', () async {
      final path = p.join(dir.path, 'raster.mbtiles');
      await writeMbTiles(path, tiles: const [(8, 100, 60), (9, 200, 121)]);

      final source = await MbTilesSource.open(path);
      addTearDown(source.close);

      expect(await source.tile(8, 100, 60), tileBytes(8, 100, 60));
      expect(await source.tile(9, 200, 121), tileBytes(9, 200, 121));
    });

    test('the TMS row flip is applied, not assumed', () async {
      final path = p.join(dir.path, 'tms.mbtiles');

      // Written flipped by the fixture, the way a real tool writes it. Asking
      // for the unflipped row must find nothing: a reader that skipped the
      // conversion would draw a vertically mirrored world, which looks
      // plausible enough to ship.
      await writeMbTiles(path, tiles: const [(8, 100, 60)]);

      final source = await MbTilesSource.open(path);
      addTearDown(source.close);

      expect(await source.tile(8, 100, 60), isNotNull);
      expect(await source.tile(8, 100, flipTmsRow(60, 8)), isNull);
      expect(flipTmsRow(60, 8), 195);
    });

    test('JPEG and WebP archives are accepted, AVIF is not', () async {
      for (final format in ['jpg', 'jpeg', 'webp']) {
        final path = p.join(dir.path, 'fmt-$format.mbtiles');
        await writeMbTiles(path, format: format);

        final source = await MbTilesSource.open(path);
        expect(source.tileFormat, format, reason: '$format should open');
        await source.close();
      }

      // A real PMTiles tile type with no decoder anywhere in Flutter. Letting
      // it import would cost the copy and produce a blank map.
      final avif = p.join(dir.path, 'avif.mbtiles');
      await writeMbTiles(avif, format: 'avif');

      await expectLater(
        MbTilesSource.open(avif),
        throwsA(
          isA<OfflineMapException>().having(
            (e) => e.problem,
            'problem',
            MapProblem.tileEncodingUnsupported,
          ),
        ),
      );
    });

    test('zoom outside the archive is refused without a query', () async {
      final path = p.join(dir.path, 'range.mbtiles');
      await writeMbTiles(path, minZoom: 8, maxZoom: 12);

      final source = await MbTilesSource.open(path);
      addTearDown(source.close);

      expect(source.coversZoom(7), isFalse);
      expect(source.coversZoom(13), isFalse);
      expect(await source.tile(16, 100, 60), isNull);
    });

    test('a missing tile is null, not an exception', () async {
      final path = p.join(dir.path, 'sparse.mbtiles');
      await writeMbTiles(path, tiles: const [(8, 100, 60)]);

      final source = await MbTilesSource.open(path);
      addTearDown(source.close);

      expect(await source.tile(8, 999, 999), isNull);
    });
  });

  group('PMTiles serves what flutter_map asks for', () {
    test('a stored tile comes back byte for byte', () async {
      final path = p.join(dir.path, 'raster.pmtiles');
      await writePmTiles(path, tiles: const [(8, 100, 60), (9, 200, 121)]);

      final source = await PmTilesSource.open(path);
      addTearDown(source.close);

      expect(await source.tile(8, 100, 60), tileBytes(8, 100, 60));
      expect(await source.tile(9, 200, 121), tileBytes(9, 200, 121));
    });

    test('coordinates are XYZ, so north stays up', () async {
      final path = p.join(dir.path, 'xyz.pmtiles');
      await writePmTiles(path, tiles: const [(8, 100, 60)]);

      final source = await PmTilesSource.open(path);
      addTearDown(source.close);

      // PMTiles is XYZ throughout — the Hilbert tile id is computed from the
      // unflipped row. Reading the flipped one must miss, or the reader has
      // borrowed MBTiles' convention and the map is upside down.
      expect(await source.tile(8, 100, 60), isNotNull);
      expect(await source.tile(8, 100, flipTmsRow(60, 8)), isNull);
    });

    test('bounds and zoom come from the header', () async {
      final path = p.join(dir.path, 'header.pmtiles');
      await writePmTiles(
        path,
        minZoom: 5,
        maxZoom: 14,
        west: 51.9,
        south: 16.6,
        east: 59.8,
        north: 26.4,
      );

      final source = await PmTilesSource.open(path);
      addTearDown(source.close);

      expect(source.minZoom, 5);
      expect(source.maxZoom, 14);
      expect(source.bounds!.west, closeTo(51.9, 0.0001));
      expect(source.bounds!.north, closeTo(26.4, 0.0001));
    });

    test('an AVIF archive is refused rather than imported blank', () async {
      final path = p.join(dir.path, 'avif.pmtiles');
      // Spec tile types: 0 unknown, 1 mvt, 2 png, 3 jpeg, 4 webp, 5 avif.
      await writePmTiles(path, tileType: 5);

      await expectLater(
        PmTilesSource.open(path),
        throwsA(
          isA<OfflineMapException>().having(
            (e) => e.problem,
            'problem',
            MapProblem.tileEncodingUnsupported,
          ),
        ),
      );
    });

    test('a truncated archive is corrupt, not a crash', () async {
      final path = p.join(dir.path, 'short.pmtiles');
      await writePmTiles(path);

      final file = File(path);
      final bytes = await file.readAsBytes();
      await file.writeAsBytes(bytes.sublist(0, 40));

      await expectLater(
        PmTilesSource.open(path),
        throwsA(isA<OfflineMapException>()),
      );
    });
  });

  group('the tile provider hands real images to flutter_map', () {
    testWidgets('an archive tile is decoded and delivered', (tester) async {
      final path = p.join(dir.path, 'png.mbtiles');
      late final MbTilesSource source;

      await tester.runAsync(() async {
        await writeMbTiles(
          path,
          tiles: const [(8, 100, 60)],
          body: (_, _, _) => pngBytes(size: 4, red: 255),
        );
        source = await MbTilesSource.open(path);
      });
      addTearDown(() => tester.runAsync(source.close));

      final provider = OfflineTileProvider(source);
      final image = await resolveTile(
        tester,
        provider.getImage(const TileCoordinates(100, 60, 8), _options),
      );

      // The whole point of this file: bytes in the archive became a decoded
      // image of the right size, through the same call flutter_map makes.
      expect(image, isNotNull);
      expect(image!.width, 4);
      expect(image.height, 4);
    });

    testWidgets('a PMTiles tile is decoded and delivered', (tester) async {
      final path = p.join(dir.path, 'png.pmtiles');
      late final PmTilesSource source;

      await tester.runAsync(() async {
        await writePmTiles(
          path,
          tiles: const [(8, 100, 60)],
          body: (_, _, _) => pngBytes(size: 8, green: 255),
        );
        source = await PmTilesSource.open(path);
      });
      addTearDown(() => tester.runAsync(source.close));

      final provider = OfflineTileProvider(source);
      final image = await resolveTile(
        tester,
        provider.getImage(const TileCoordinates(100, 60, 8), _options),
      );

      expect(image, isNotNull);
      expect(image!.width, 8);
    });

    testWidgets('a hole in the archive is filled from the network', (
      tester,
    ) async {
      final path = p.join(dir.path, 'holes.mbtiles');
      late final MbTilesSource source;

      await tester.runAsync(() async {
        await writeMbTiles(
          path,
          tiles: const [(8, 100, 60)],
          body: (_, _, _) => pngBytes(size: 4),
        );
        source = await MbTilesSource.open(path);
      });
      addTearDown(() => tester.runAsync(source.close));

      final network = _StubNetwork(pngBytes(size: 16));
      var fellBack = false;

      final provider = OfflineTileProvider.withNetworkFallback(
        source,
        network: network,
        onFellBack: () => fellBack = true,
      );

      // Held by the archive: the network must not be touched at all.
      final local = await resolveTile(
        tester,
        provider.getImage(const TileCoordinates(100, 60, 8), _options),
      );
      expect(local!.width, 4);
      expect(network.requested, isEmpty);
      expect(fellBack, isFalse);

      // Not held: the network answers, and the host is told once.
      final remote = await resolveTile(
        tester,
        provider.getImage(const TileCoordinates(101, 60, 8), _options),
      );
      expect(remote!.width, 16);
      expect(network.requested, hasLength(1));
      expect(fellBack, isTrue);
    });

    testWidgets('offline-only never reaches for the network', (tester) async {
      final path = p.join(dir.path, 'strict.mbtiles');
      late final MbTilesSource source;

      await tester.runAsync(() async {
        await writeMbTiles(path, tiles: const [(8, 100, 60)]);
        source = await MbTilesSource.open(path);
      });
      addTearDown(() => tester.runAsync(source.close));

      // No fallback at all: a mode that promises "never uses data" must not
      // quietly issue a request because one tile was missing.
      final provider = OfflineTileProvider(source);
      final image = await resolveTile(
        tester,
        provider.getImage(const TileCoordinates(400, 400, 8), _options),
      );

      // A blank tile, reported as an error to flutter_map so it draws
      // nothing — and no crash, which is the part that matters.
      expect(image, isNull);
    });

    testWidgets('a dead network leaves a hole, never an exception', (
      tester,
    ) async {
      final path = p.join(dir.path, 'dead.mbtiles');
      late final MbTilesSource source;

      await tester.runAsync(() async {
        await writeMbTiles(path, tiles: const [(8, 100, 60)]);
        source = await MbTilesSource.open(path);
      });
      addTearDown(() => tester.runAsync(source.close));

      final provider = OfflineTileProvider.withNetworkFallback(
        source,
        network: _StubNetwork(null),
      );

      final image = await resolveTile(
        tester,
        provider.getImage(const TileCoordinates(999, 999, 8), _options),
      );

      expect(image, isNull);
    });

    testWidgets('the wrapped network provider inherits the User-Agent', (
      tester,
    ) async {
      final path = p.join(dir.path, 'agent.mbtiles');
      late final MbTilesSource source;

      await tester.runAsync(() async {
        await writeMbTiles(path);
        source = await MbTilesSource.open(path);
      });
      addTearDown(() => tester.runAsync(source.close));

      final provider = OfflineTileProvider.withNetworkFallback(source);

      // TileLayer stamps its agent onto the provider it is handed, after
      // construction. OpenStreetMap's usage policy requires one, so a wrapped
      // provider with its own empty header map would fetch their tiles
      // anonymously — a policy violation nobody would notice.
      TileLayer(
        urlTemplate: 'https://example.invalid/{z}/{x}/{y}.png',
        userAgentPackageName: 'com.shashvat.carTracker',
        tileProvider: provider,
      );

      expect(
        provider.fallback!.headers['User-Agent'],
        provider.headers['User-Agent'],
      );
      expect(provider.headers['User-Agent'], contains('carTracker'));
    });
  });

  group('a real FlutterMap draws from an archive', () {
    testWidgets('the layer mounts, opens the file and asks for tiles', (
      tester,
    ) async {
      final storage = fixtureDirectory('offline_rendering_mounted');
      final incoming = fixtureDirectory('offline_rendering_incoming');
      final path = p.join(incoming.path, 'city.mbtiles');

      late final OfflineMapService offline;
      late final MapSettingsService settings;
      late final OfflineMap map;

      await tester.runAsync(() async {
        await writeMbTiles(
          path,
          bounds: '55.0,24.8,55.6,25.4',
          minZoom: 8,
          maxZoom: 12,
          tiles: const [(12, 2412, 1622)],
          body: (_, _, _) => pngBytes(size: 4, blue: 255),
        );

        offline = OfflineMapService.forTesting(
          dao: OfflineMapDao(),
          storage: storage,
        );
        await offline.load();
        map = (await offline.import(await offline.inspect(path)))!;

        // Opened here rather than by the layer: sqflite's FFI factory blocks
        // forever when a database is opened from inside a widget test's
        // clock. The layer then finds it already cached, which is exactly
        // what happens on a device the second time a map is drawn.
        await offline.openSource(map);

        settings = MapSettingsService.withStore(InMemorySettingsStore());
        await settings.load();
        await settings.setSourceMode(MapSourceMode.offline);
        settings.setOfflineMaps(offline.maps);
        settings.setLocation(LatLng(25.2, 55.3));
      });

      addTearDown(() => tester.runAsync(() => offline.delete(map.id!)));

      tester.view.physicalSize = const Size(390 * 3, 700 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FlutterMap(
              options: MapOptions(
                initialCenter: LatLng(25.2, 55.3),
                initialZoom: 12,
              ),
              children: [AppTileLayer(settings: settings, offline: offline)],
            ),
          ),
        ),
      );

      // The archive is opened off a real file, so the fake clock has to be
      // stepped over for the layer to receive it.
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // A TileLayer really is in the tree, reading a file rather than a URL,
      // and clamped to what the archive holds. Nothing above this line knows
      // any of that — the same widget draws OpenStreetMap.
      final layer = tester.widget<TileLayer>(find.byType(TileLayer));
      expect(layer.urlTemplate, isNull);
      expect(layer.tileProvider, isA<OfflineTileProvider>());
      expect(layer.maxNativeZoom, 12);
      expect(layer.minNativeZoom, 8);
      expect(tester.takeException(), isNull);

      // And the provider it mounted with serves the tile that is in the file.
      final image = await resolveTile(
        tester,
        layer.tileProvider.getImage(
          const TileCoordinates(2412, 1622, 12),
          layer,
        ),
      );
      expect(image!.width, 4);
    });
  });
}
