import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/screens/settings/widgets/maps_section.dart';
import 'package:car_tracker/screens/shared/app_tile_layer.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/database/dao/offline_map_dao.dart';
import 'package:car_tracker/models/offline_map.dart';
import 'package:car_tracker/services/offline_map_service.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:car_tracker/core/offline/geo_bounds.dart';
import 'package:car_tracker/core/offline/offline_map_format.dart';
import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:car_tracker/core/offline/vector/vector_schema.dart' as vs;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

/// A fresh, database-free service per test, so no test can inherit another's
/// provider or leave a key behind in the app's own settings.
late MapSettingsService settings;
late OfflineMapService offline;

Future<void> pumpMaps(WidgetTester tester, {double scale = 1.0}) async {
  tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: MapsSection(settings: settings, offline: offline),
        ),
      ),
    ),
  );

  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// A registered archive, described but never opened.
OfflineMap archive({
  required int id,
  String name = 'Archive',
  GeoBounds? bounds,
  int minZoom = 8,
  int maxZoom = 12,
  OfflineMapStatus status = OfflineMapStatus.ready,
  TileContent content = TileContent.raster,
  vs.VectorSchema schema = vs.VectorSchema.unknown,
}) {
  return OfflineMap(
    id: id,
    name: name,
    format: OfflineMapFormat.mbtiles,
    origin: OfflineMapOrigin.imported,
    path: '/nowhere/$name.mbtiles',
    sizeBytes: 1024,
    createdAt: DateTime(2026, 1, id),
    bounds: bounds,
    minZoom: minZoom,
    maxZoom: maxZoom,
    status: status,
    content: content,
    schema: schema,
  );
}

const dubaiBounds = GeoBounds(west: 55.0, south: 24.8, east: 55.6, north: 25.4);
const uaeBounds = GeoBounds(west: 51.5, south: 22.6, east: 56.4, north: 26.1);
final inDubai = LatLng(25.2, 55.3);
final inSalalah = LatLng(17.0, 54.1);

/// Puts the section on MapTiler, which is where the key and style rows live.
Future<void> selectMapTiler(WidgetTester tester) async {
  await settings.setKind(MapProviderKind.maptiler);
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    settings = MapSettingsService.withStore(InMemorySettingsStore());
    await settings.load();

    // Its own registry, backed by nothing: these tests are about the settings
    // UI, not about storage.
    offline = OfflineMapService.forTesting(dao: _EmptyOfflineMapDao());
    await offline.load();
  });

  group('what a fresh installation gets', () {
    test('the default provider is OpenStreetMap', () async {
      expect(settings.kind, MapProviderKind.openStreetMap);
    });

    test('the map draws immediately, with nothing configured', () async {
      // The point of the default: no key, no account, no setup step between
      // installing the app and seeing a map.
      expect(settings.hasStoredMapTilerKey, isFalse);
      expect(settings.config.isUsable, isTrue);
      expect(settings.config.problem, isNull);
    });

    test('no style choice is offered, because there is only one', () async {
      expect(settings.availableStyles, [MapStyle.standard]);
      expect(settings.config.hasStyleChoice, isFalse);
    });
  });

  testWidgets('a custom vehicle marker color is saved and can be reset', (
    tester,
  ) async {
    final store = InMemorySettingsStore();
    settings = MapSettingsService.withStore(store);
    await settings.load();
    await pumpMaps(tester);

    final row = find.text('Vehicle Marker Color');
    await tapAndSettle(tester, row);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Hex color'),
      '#D45119',
    );
    await tapAndSettle(tester, find.text('Save'));

    final reloaded = MapSettingsService.withStore(store);
    await reloaded.load();
    expect(reloaded.vehicleMarkerColor, const Color(0xFFD45119));
    expect(find.text('Custom'), findsOneWidget);

    await tapAndSettle(tester, row);
    await tapAndSettle(tester, find.text('Automatic').last);
    await reloaded.load();
    expect(reloaded.vehicleMarkerColor, isNull);
  });

  group('an existing installation keeps what it chose', () {
    test(
      'a stored MapTiler selection is not replaced by the default',
      () async {
        // Exactly the row an earlier version of the app wrote.
        final store = InMemorySettingsStore()
          ..values[MapSettingsService.providerKey] = 'maptiler'
          ..values[MapSettingsService.maptilerKeyKey] = 'existing-key';

        final service = MapSettingsService.withStore(store);
        await service.load();

        expect(service.kind, MapProviderKind.maptiler);
        expect(service.hasStoredMapTilerKey, isTrue);
        expect(service.config.isUsable, isTrue);
      },
    );

    test('a stored custom provider is not replaced by the default', () async {
      final store = InMemorySettingsStore()
        ..values[MapSettingsService.providerKey] = 'custom'
        ..values[MapSettingsService.customUrlKey] =
            'https://tiles.example.com/{z}/{x}/{y}.png';

      final service = MapSettingsService.withStore(store);
      await service.load();

      expect(service.kind, MapProviderKind.custom);
      expect(service.config.isUsable, isTrue);
    });

    test(
      'loading writes nothing, so no stored choice can be clobbered',
      () async {
        final store = InMemorySettingsStore()
          ..values[MapSettingsService.providerKey] = 'maptiler';

        await MapSettingsService.withStore(store).load();

        // Reading the settings must not be what changes them.
        expect(store.values[MapSettingsService.providerKey], 'maptiler');
        expect(store.values.containsKey(MapSettingsService.styleKey), isFalse);
      },
    );
  });

  group('persistence', () {
    test('the chosen provider survives a reload', () async {
      final store = InMemorySettingsStore();
      final first = MapSettingsService.withStore(store);
      await first.setKind(MapProviderKind.custom);

      // A second service over the same store is what the next launch sees.
      final next = MapSettingsService.withStore(store);
      await next.load();

      expect(next.kind, MapProviderKind.custom);
    });

    test('the chosen style survives a reload', () async {
      final store = InMemorySettingsStore();
      final first = MapSettingsService.withStore(store);
      await first.setKind(MapProviderKind.maptiler);
      await first.setStyle(MapStyle.satellite);

      final next = MapSettingsService.withStore(store);
      await next.load();

      expect(next.storedStyle, MapStyle.satellite);
      expect(next.style, MapStyle.satellite);
    });

    test(
      'a style chosen for MapTiler waits while another provider draws',
      () async {
        await settings.setKind(MapProviderKind.maptiler);
        await settings.setStyle(MapStyle.satellite);

        await settings.setKind(MapProviderKind.openStreetMap);

        // Ignored while it cannot be drawn, but not thrown away.
        expect(settings.style, MapStyle.standard);
        expect(settings.storedStyle, MapStyle.satellite);
        expect(settings.config.isUsable, isTrue);

        await settings.setKind(MapProviderKind.maptiler);
        expect(settings.style, MapStyle.satellite);
      },
    );

    test('a custom provider survives a reload in full', () async {
      final store = InMemorySettingsStore();
      final first = MapSettingsService.withStore(store);
      await first.setKind(MapProviderKind.custom);
      await first.setCustom(
        const CustomProviderSettings(
          tileUrl: 'https://tiles.example.com/{z}/{x}/{y}.png',
          apiKey: 'abc',
          name: 'Mine',
          attribution: '© Someone',
        ),
      );

      final next = MapSettingsService.withStore(store);
      await next.load();

      final custom = next.custom;
      expect(custom.tileUrl, 'https://tiles.example.com/{z}/{x}/{y}.png');
      expect(custom.name, 'Mine');
      expect(custom.attribution, '© Someone');
      expect(next.config.isUsable, isTrue);
    });

    test('a stored key is reported without being handed out', () async {
      expect(settings.hasStoredMapTilerKey, isFalse);

      await settings.setMapTilerKey('secret');
      expect(settings.hasStoredMapTilerKey, isTrue);

      await settings.setKind(MapProviderKind.maptiler);
      // The service exposes no getter for the key itself, only whether one
      // exists; the resolved config is the single place it is used.
      expect(settings.config.isUsable, isTrue);

      await settings.setMapTilerKey('');
      expect(settings.hasStoredMapTilerKey, isFalse);
      expect(settings.config.problem, MapProviderProblem.missingApiKey);
    });

    test('switching provider re-resolves what the map should draw', () async {
      expect(settings.config.kind, MapProviderKind.openStreetMap);

      await settings.setKind(MapProviderKind.custom);
      expect(settings.config.kind, MapProviderKind.custom);
      // Unconfigured custom: a named problem rather than a stale OSM URL.
      expect(settings.config.isUsable, isFalse);
    });

    test('listeners are told, so open maps redraw', () async {
      await settings.setKind(MapProviderKind.maptiler);

      var notifications = 0;
      void listener() => notifications++;
      settings.addListener(listener);
      addTearDown(() => settings.removeListener(listener));

      await settings.setStyle(MapStyle.dark);
      expect(notifications, 1);

      await settings.setStyle(MapStyle.dark);
      expect(notifications, 1, reason: 'no change, no redraw');
    });
  });

  group('the first-launch offer', () {
    test('has not been made on a fresh installation', () async {
      expect(settings.hasSeenProviderIntro, isFalse);
    });

    test('is remembered, so it is made once', () async {
      final store = InMemorySettingsStore();
      final first = MapSettingsService.withStore(store);
      await first.load();
      await first.markProviderIntroSeen();

      final next = MapSettingsService.withStore(store);
      await next.load();

      expect(next.hasSeenProviderIntro, isTrue);
    });
  });

  group('attribution', () {
    Future<void> pumpAttribution(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MapAttribution(settings: settings)),
        ),
      );
      await tester.pump();
    }

    testWidgets('OpenStreetMap is credited, because its licence says so', (
      tester,
    ) async {
      await pumpAttribution(tester);

      expect(find.textContaining('OpenStreetMap'), findsOneWidget);
    });

    testWidgets('the credit follows the provider', (tester) async {
      await settings.setMapTilerKey('k');
      await settings.setKind(MapProviderKind.maptiler);
      await pumpAttribution(tester);

      expect(find.textContaining('MapTiler'), findsOneWidget);
    });

    testWidgets('a provider that cannot draw credits nobody', (tester) async {
      await settings.setKind(MapProviderKind.maptiler);
      await pumpAttribution(tester);

      // Nothing is on screen to attribute.
      expect(find.byType(Text), findsNothing);
    });

    testWidgets('the credit never carries the tile URL or the key', (
      tester,
    ) async {
      await settings.setMapTilerKey('super-secret-key');
      await settings.setKind(MapProviderKind.maptiler);
      await pumpAttribution(tester);

      expect(find.textContaining('super-secret-key'), findsNothing);
      expect(find.textContaining('http'), findsNothing);
    });
  });

  group('Automatic chooses between the two', () {
    setUp(() {
      settings.setOfflineMaps([
        archive(id: 1, name: 'Dubai', bounds: dubaiBounds),
      ]);
    });

    test('an archive covering here wins outright', () {
      settings.setLocation(inDubai);

      // Offline-first, not offline-as-a-fallback. The file is already on the
      // device: waiting for a network request to fail before reading it would
      // be slower in every case and useless in a tunnel.
      expect(settings.config.isOffline, isTrue);
      expect(settings.config.offlineMapId, 1);
      expect(settings.config.isUsable, isTrue);
    });

    test('the network still sits behind it', () {
      settings.setLocation(inDubai);

      expect(settings.offlineHasNetworkFallback, isTrue);
      expect(settings.onlineConfig.kind, MapProviderKind.openStreetMap);
    });

    test('outside its coverage the online provider draws', () {
      settings.setLocation(inSalalah);

      expect(settings.config.isOffline, isFalse);
      expect(settings.config.kind, MapProviderKind.openStreetMap);
    });

    test('with neither available, the message is the useful one', () async {
      // MapTiler with no key cannot draw, and the archive does not reach
      // Salalah, so there is genuinely no map for this area.
      await settings.setKind(MapProviderKind.maptiler);
      settings.setLocation(inSalalah);

      expect(settings.config.isUsable, isFalse);
      expect(
        settings.config.problem,
        MapProviderProblem.outsideOfflineCoverage,
      );
    });

    test('a damaged archive is not chosen', () {
      settings.setOfflineMaps([
        archive(id: 1, bounds: dubaiBounds, status: OfflineMapStatus.damaged),
      ]);
      settings.setLocation(inDubai);

      expect(settings.config.isOffline, isFalse);
      expect(settings.hasOfflineMaps, isFalse);
    });

    test('Offline only never falls through to the network', () async {
      await settings.setSourceMode(MapSourceMode.offline);
      settings.setLocation(inSalalah);

      expect(settings.offlineHasNetworkFallback, isFalse);
      expect(settings.config.isUsable, isFalse);
      expect(
        settings.config.problem,
        MapProviderProblem.outsideOfflineCoverage,
      );
    });

    test('Online only ignores the archive entirely', () async {
      await settings.setSourceMode(MapSourceMode.online);
      settings.setLocation(inDubai);

      expect(settings.config.isOffline, isFalse);
      expect(settings.offlineHasNetworkFallback, isFalse);
    });

    test('a pinned map is never swapped for another', () async {
      settings.setOfflineMaps([
        archive(id: 1, name: 'Dubai', bounds: dubaiBounds),
        archive(id: 2, name: 'World'),
      ]);
      await settings.setPreferredOfflineMap(1);
      settings.setLocation(inSalalah);

      // The world map would cover Salalah. Substituting it would put the user
      // in front of a map they did not choose and cannot tell apart.
      expect(settings.activeOfflineMap, isNull);
      expect(settings.config.isOffline, isFalse);
    });

    test('deleting the pinned map hands the choice back', () async {
      await settings.setPreferredOfflineMap(1);
      settings.setOfflineMaps([archive(id: 2, name: 'Other')]);

      expect(settings.preferredOfflineMapId, isNull);
    });
  });

  group('zoom decides which archive, and how deep to ask', () {
    test('a city archive is not asked to draw the whole country', () {
      settings.setOfflineMaps([
        archive(
          id: 1,
          name: 'City',
          bounds: dubaiBounds,
          minZoom: 12,
          maxZoom: 16,
        ),
        archive(id: 2, name: 'Country', minZoom: 4, maxZoom: 9),
      ]);
      settings.setLocation(inDubai);

      settings.setZoom(14);
      expect(settings.activeOfflineMap!.name, 'City');

      // At z6 the city archive holds nothing, and asking it for the country
      // would be thousands of z12 tiles for one screen.
      settings.setZoom(6);
      expect(settings.activeOfflineMap!.name, 'Country');
    });

    test('a pinch does not re-resolve the basemap', () {
      var notifications = 0;
      settings.addListener(() => notifications++);

      settings.setZoom(14.0);
      settings.setZoom(14.1);
      settings.setZoom(13.9);
      settings.setZoom(14.4);

      // All four round to 14. Only the first is a real change.
      expect(notifications, 1);
    });

    test('Offline only scales the deepest tile instead of blanking', () async {
      settings.setOfflineMaps([
        archive(id: 1, bounds: dubaiBounds, minZoom: 8, maxZoom: 12),
      ]);
      settings.setLocation(inDubai);
      await settings.setSourceMode(MapSourceMode.offline);

      // `maxZoom` would hide the layer past z12 — a blank screen one pinch in.
      // The native limit tells flutter_map to scale z12 up instead.
      expect(settings.maxNativeZoom, 12);
      expect(settings.minNativeZoom, 8);
    });

    test('Automatic hands the deeper zooms to the network', () {
      settings.setOfflineMaps([
        archive(id: 1, bounds: dubaiBounds, minZoom: 8, maxZoom: 12),
      ]);
      settings.setLocation(inDubai);

      expect(settings.config.isOffline, isTrue);
      // OpenStreetMap goes to 19, so zooming past the archive fetches real
      // tiles rather than stretching one across the screen.
      expect(settings.maxNativeZoom, 19);
      expect(settings.minNativeZoom, 0);
    });
  });

  group('Automatic understands vector archives too', () {
    test('a vector archive with a style is chosen like any other', () {
      settings.setOfflineMaps([
        archive(
          id: 1,
          name: 'Dubai Vector',
          bounds: dubaiBounds,
          content: TileContent.vector,
          schema: vs.VectorSchema.protomaps,
        ),
      ]);
      settings.setLocation(inDubai);

      expect(settings.config.isOffline, isTrue);
      expect(settings.config.isVector, isTrue);
      expect(settings.config.styleSheet!.schema, vs.VectorSchema.protomaps);
    });

    test('the style decides what the controls sit on', () async {
      settings.setOfflineMaps([
        archive(
          id: 1,
          bounds: dubaiBounds,
          content: TileContent.vector,
          schema: vs.VectorSchema.protomaps,
        ),
      ]);
      settings.setLocation(inDubai);

      // A raster archive reports `imagery`, because the app cannot know what
      // it draws. A vector archive is drawn with colours the app chose, so
      // the contrast system gets the real answer — and never learns that a
      // vector renderer exists.
      expect(settings.config.surface, MapSurface.light);
    });

    test('a vector archive with no possible style is not chosen', () {
      settings.setOfflineMaps([
        archive(
          id: 1,
          bounds: dubaiBounds,
          content: TileContent.vector,
          // Layers no bundled style knows.
          schema: vs.VectorSchema.unknown,
        ),
      ]);
      settings.setLocation(inDubai);

      // Geometry with no appearance is not a map yet, and saying "ready"
      // would be a promise of a blank screen.
      expect(settings.config.isOffline, isFalse);
      expect(settings.hasOfflineMaps, isFalse);
    });

    test('raster is preferred over nothing, vector over nothing, and the '
        'rule between them is the usual one', () {
      settings.setOfflineMaps([
        archive(id: 1, name: 'Wide raster', bounds: uaeBounds),
        archive(
          id: 2,
          name: 'Narrow vector',
          bounds: dubaiBounds,
          content: TileContent.vector,
          schema: vs.VectorSchema.protomaps,
        ),
      ]);
      settings.setLocation(inDubai);

      // Smallest declared area wins, exactly as it did before vector existed.
      // Renderer never enters the decision.
      expect(settings.activeOfflineMap!.name, 'Narrow vector');
    });

    test('standing still does not make the map change under you', () {
      settings.setOfflineMaps([
        archive(id: 1, name: 'A', bounds: dubaiBounds),
        archive(
          id: 2,
          name: 'B',
          bounds: dubaiBounds,
          content: TileContent.vector,
          schema: vs.VectorSchema.protomaps,
        ),
      ]);
      settings.setLocation(inDubai);
      settings.setZoom(14);

      final first = settings.activeOfflineMap!.id;

      // GPS jitter while parked: the location and zoom barely move.
      for (var i = 0; i < 20; i++) {
        settings.setZoom(14 + i * 0.01);
        expect(settings.activeOfflineMap!.id, first);
      }
    });
  });

  group('the Maps settings section', () {
    testWidgets('syncs loaded offline maps while Home is still mounted', (
      tester,
    ) async {
      final showSettings = ValueNotifier(false);
      addTearDown(showSettings.dispose);
      await settings.setPreferredOfflineMap(1);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                MapContrastScope(
                  settings: settings,
                  child: const Text('Home map'),
                ),
                Expanded(
                  child: ValueListenableBuilder(
                    valueListenable: showSettings,
                    builder: (context, showing, child) => showing
                        ? SingleChildScrollView(
                            child: MapsSection(
                              settings: settings,
                              offline: offline,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      showSettings.value = true;
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('Home map'), findsOneWidget);
      expect(find.text('Maps'), findsOneWidget);
      expect(settings.preferredOfflineMapId, isNull);
    });

    testWidgets('names the provider that is drawing', (tester) async {
      await pumpMaps(tester);

      // SettingsSection upper-cases its heading.
      expect(find.text('Maps'), findsOneWidget);
      expect(find.text('Provider'), findsOneWidget);
      expect(find.textContaining('OpenStreetMap'), findsWidgets);
    });

    testWidgets('offers all three providers and switches between them', (
      tester,
    ) async {
      await pumpMaps(tester);

      await tapAndSettle(tester, find.text('Provider'));

      expect(find.text('Map Provider'), findsOneWidget);
      for (final kind in MapProviderKind.values) {
        expect(find.text(kind.label), findsWidgets, reason: kind.name);
        expect(find.text(kind.description), findsOneWidget, reason: kind.name);
      }

      await tapAndSettle(tester, find.text('Custom').last);

      expect(settings.kind, MapProviderKind.custom);
    });

    testWidgets('style and key rows belong to MapTiler only', (tester) async {
      await pumpMaps(tester);

      // OpenStreetMap draws one look and needs no key, so neither row is a
      // question worth asking.
      expect(find.text('Map Style'), findsNothing);
      expect(find.text('MapTiler API Key'), findsNothing);
      expect(find.text('Custom Provider'), findsNothing);

      await selectMapTiler(tester);
      expect(find.text('Map Style'), findsOneWidget);
      expect(find.text('MapTiler API Key'), findsOneWidget);

      await settings.setKind(MapProviderKind.custom);
      await tester.pump();

      expect(find.text('Map Style'), findsNothing);
      expect(find.text('MapTiler API Key'), findsNothing);
      expect(find.text('Custom Provider'), findsOneWidget);
    });

    testWidgets('the style picker lists what MapTiler actually draws', (
      tester,
    ) async {
      await pumpMaps(tester);
      await selectMapTiler(tester);

      await tapAndSettle(tester, find.text('Map Style'));

      for (final style in MapProviderKind.maptiler.supportedStyles) {
        expect(find.text(style.label), findsWidgets, reason: style.name);
        // findsWidgets, not findsOneWidget: the current style's description
        // is also the subtitle of the row that opened this sheet.
        expect(
          find.text(style.description),
          findsWidgets,
          reason: '${style.name} is offered without saying what it is',
        );
      }

      await tapAndSettle(tester, find.text(MapStyle.satellite.label).last);
      expect(settings.style, MapStyle.satellite);
    });

    testWidgets('a style MapTiler has is never offered for another provider', (
      tester,
    ) async {
      await pumpMaps(tester);

      // OpenStreetMap: no picker at all, and nothing anywhere claiming it can
      // draw satellite imagery.
      expect(find.text(MapStyle.satellite.label), findsNothing);
      expect(find.text('Map Style'), findsNothing);

      await settings.setKind(MapProviderKind.custom);
      await tester.pump();

      expect(find.text(MapStyle.satellite.label), findsNothing);
      expect(find.text('Map Style'), findsNothing);
    });

    testWidgets('choosing MapTiler with no key explains itself', (
      tester,
    ) async {
      await pumpMaps(tester);
      await selectMapTiler(tester);

      // A useful configuration state, not a crash and not a blank row.
      expect(
        find.text(MapProviderProblem.missingApiKey.message),
        findsOneWidget,
      );
      expect(find.text('Not set'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the key field is obscured and can be revealed', (
      tester,
    ) async {
      await pumpMaps(tester);
      await selectMapTiler(tester);

      await tapAndSettle(tester, find.text('MapTiler API Key'));

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.obscureText, isTrue);
      expect(field.autocorrect, isFalse);

      await tapAndSettle(tester, find.byTooltip('Show key'));
      expect(
        tester.widget<TextField>(find.byType(TextField)).obscureText,
        isFalse,
      );
    });

    testWidgets('a key can be added from Settings after skipping the offer', (
      tester,
    ) async {
      await settings.markProviderIntroSeen();
      await pumpMaps(tester);
      await selectMapTiler(tester);

      await tapAndSettle(tester, find.text('MapTiler API Key'));
      await tester.enterText(find.byType(TextField), 'a-key');
      await tapAndSettle(tester, find.text('Save'));

      expect(settings.hasStoredMapTilerKey, isTrue);
      expect(settings.config.isUsable, isTrue);
      expect(find.text('Set'), findsOneWidget);
    });

    testWidgets('a stored key can be replaced or cleared', (tester) async {
      await settings.setMapTilerKey('existing');
      await pumpMaps(tester);
      await selectMapTiler(tester);

      await tapAndSettle(tester, find.text('MapTiler API Key'));

      // The stored key is never read back into the field.
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      expect(find.text('Clear'), findsOneWidget);

      await tapAndSettle(tester, find.text('Clear'));
      expect(settings.hasStoredMapTilerKey, isFalse);
    });

    testWidgets('a malformed custom URL is refused with an explanation', (
      tester,
    ) async {
      await settings.setKind(MapProviderKind.custom);
      await pumpMaps(tester);

      await tapAndSettle(tester, find.text('Custom Provider'));
      await tester.enterText(
        find.byType(TextField).first,
        'https://example.com/tiles.png',
      );
      await tapAndSettle(tester, find.text('Save'));

      // Still open, with the reason shown, and nothing saved.
      expect(find.textContaining('{z}'), findsWidgets);
      expect(settings.custom.isConfigured, isFalse);
    });

    testWidgets('a valid custom URL saves and starts drawing', (tester) async {
      await settings.setKind(MapProviderKind.custom);
      await pumpMaps(tester);

      await tapAndSettle(tester, find.text('Custom Provider'));
      await tester.enterText(
        find.byType(TextField).first,
        'https://tiles.example.com/{z}/{x}/{y}.png',
      );
      await tapAndSettle(tester, find.text('Save'));

      expect(settings.custom.isConfigured, isTrue);
      expect(settings.config.isUsable, isTrue);
    });

    testWidgets('offline maps are offered, and nothing is promised', (
      tester,
    ) async {
      await pumpMaps(tester);

      // This assertion used to be the opposite: before the offline subsystem
      // existed, any mention of it would have been a promise the code could
      // not keep. It now exists, so the row is real — and the "coming soon"
      // check stays, because a placeholder is still a promise.
      expect(find.text('Offline Maps'), findsOneWidget);
      expect(find.text('Map Source'), findsOneWidget);
      expect(find.textContaining('Coming soon'), findsNothing);
    });

    testWidgets('with nothing imported, the row says so plainly', (
      tester,
    ) async {
      await pumpMaps(tester);

      expect(find.text('None'), findsOneWidget);
      expect(
        find.textContaining('Import an MBTiles or PMTiles archive'),
        findsOneWidget,
      );
    });

    testWidgets('the source mode can be changed', (tester) async {
      await pumpMaps(tester);

      expect(settings.sourceMode, MapSourceMode.automatic);

      await tapAndSettle(tester, find.text('Map Source'));

      for (final mode in MapSourceMode.values) {
        expect(find.text(mode.label), findsWidgets, reason: mode.name);
      }

      await tapAndSettle(tester, find.text(MapSourceMode.offline.label).last);
      expect(settings.sourceMode, MapSourceMode.offline);
    });

    for (final scale in [1.3, 2.0]) {
      testWidgets('no overflow at ${scale}x', (tester) async {
        await pumpMaps(tester, scale: scale);
        expect(tester.takeException(), isNull);
        expect(find.text('Provider'), findsOneWidget);

        await selectMapTiler(tester);
        expect(tester.takeException(), isNull);
        expect(find.text('MapTiler API Key'), findsOneWidget);
      });
    }
  });
}

/// A registry with nothing in it and no database behind it.
class _EmptyOfflineMapDao extends OfflineMapDao {
  @override
  Future<List<OfflineMap>> getAll() async => const [];
}
