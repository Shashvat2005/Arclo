import 'dart:io';

import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/core/offline/offline_map_selection.dart';
import 'package:car_tracker/database/dao/location_point_dao.dart';
import 'package:car_tracker/database/dao/stop_dao.dart';
import 'package:car_tracker/database/dao/trip_dao.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/offline_map_service.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:car_tracker/services/trip/trip_analyzer.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;

import 'support/offline_fixtures.dart';
import 'support/test_database.dart';

/// The rule this whole subsystem is built around: the map may fail in any way
/// at any time, and the trip keeps recording.
///
/// Every test here breaks the map on purpose while a real recording is under
/// way, then checks the recording. If any of these ever fails, a user loses a
/// drive because a tile server was down.

final DateTime t0 = DateTime.utc(2026, 8, 21, 7, 0, 0);

const double metresPerDegree = 111190.0;

LocationPoint fix({double second = 0, double north = 0, double speed = 12}) {
  return LocationPoint(
    latitude: 25.2 + north / metresPerDegree,
    longitude: 55.3,
    altitude: 10,
    speed: speed,
    bearing: 0,
    accuracy: 4,
    timestamp: t0.add(Duration(milliseconds: (second * 1000).round())),
  );
}

late Directory storage;
late Directory incoming;
late OfflineMapService offline;
late MapSettingsService settings;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late int vehicleId;
  final trips = TripService.instance;

  setUpAll(() async {
    await useIsolatedDatabase('offline_tracking_isolation');
    vehicleId = (await VehicleService.instance.createVehicle(
      const Vehicle(name: 'Camry'),
    ))!;
  });

  setUp(() async {
    storage = fixtureDirectory('offline_isolation_storage');
    incoming = fixtureDirectory('offline_isolation_incoming');

    offline = OfflineMapService.forTesting(storage: storage);
    await offline.load();
    await offline.deleteAll();

    settings = MapSettingsService.withStore(InMemorySettingsStore());
    await settings.load();
  });

  tearDown(() async {
    if (trips.isRecording) {
      await trips.finishTrip(endPoint: fix(second: 999, north: 900));
    }
  });

  Future<int> startTrip() async {
    await trips.startTrip(
      name: 'Offline drive',
      startPoint: fix(),
      vehicleId: vehicleId,
    );
    return trips.currentTripId!;
  }

  group('the map can fail in any way, mid-recording', () {
    test('every offline failure leaves the trip recording', () async {
      final id = await startTrip();
      await trips.recordPoint(fix(second: 2, north: 40));

      final breakages = <String, Future<void> Function()>{
        'no offline map registered': () async {
          settings.setOfflineMaps(const []);
          await settings.setSourceMode(MapSourceMode.offline);
        },
        'the chosen map does not cover here': () async {
          await writeMbTiles(
            p.join(incoming.path, 'far.mbtiles'),
            bounds: '-10,-10,-9,-9',
          );
          final map = await offline.import(
            await offline.inspect(p.join(incoming.path, 'far.mbtiles')),
          );
          settings.setOfflineMaps(offline.maps);
          settings.setLocation(LatLng(25.2, 55.3));
          await settings.setPreferredOfflineMap(map!.id);
        },
        'the archive file is deleted underneath us': () async {
          for (final map in offline.maps) {
            final file = File(map.path);
            if (file.existsSync()) await file.delete();
          }
          await offline.verifyAll();
          settings.setOfflineMaps(offline.maps);
        },
        'the online provider has no key': () async {
          await settings.setSourceMode(MapSourceMode.online);
          await settings.setKind(MapProviderKind.maptiler);
        },
        'a custom provider is misconfigured': () async {
          await settings.setKind(MapProviderKind.custom);
        },
        'back to automatic with nothing to fall back to': () async {
          await settings.setSourceMode(MapSourceMode.automatic);
          await settings.setKind(MapProviderKind.openStreetMap);
        },
      };

      for (final entry in breakages.entries) {
        await entry.value();

        expect(
          trips.isRecording,
          isTrue,
          reason: '${entry.key}: the recording stopped',
        );
        expect(
          trips.currentTripId,
          id,
          reason: '${entry.key}: a different trip appeared',
        );
      }

      // And fixes still arrive and are still kept after all of that.
      await trips.recordPoint(fix(second: 6, north: 120));
      await trips.recordPoint(fix(second: 9, north: 200));
      await trips.finishTrip(endPoint: fix(second: 12, north: 280));

      final stored = await LocationPointDao().getByTripId(id);
      expect(stored.length, greaterThanOrEqualTo(3));
      expect((await TripDao().getById(id))!.endTime, isNotNull);
    });

    test('cycling through every provider never restarts the trip', () async {
      await writeMbTiles(
        p.join(incoming.path, 'here.mbtiles'),
        bounds: '55.0,24.8,55.6,25.4',
      );
      await offline.import(
        await offline.inspect(p.join(incoming.path, 'here.mbtiles')),
      );
      settings.setOfflineMaps(offline.maps);
      settings.setLocation(LatLng(25.2, 55.3));

      final id = await startTrip();
      await trips.recordPoint(fix(second: 2, north: 40));

      // The tour a user can actually perform from Settings while driving.
      final tour = <Future<void> Function()>[
        () => settings.setKind(MapProviderKind.openStreetMap),
        () => settings.setKind(MapProviderKind.maptiler),
        () => settings.setSourceMode(MapSourceMode.offline),
        () => settings.setKind(MapProviderKind.custom),
        () => settings.setSourceMode(MapSourceMode.automatic),
        () => settings.setKind(MapProviderKind.openStreetMap),
      ];

      final before = (await LocationPointDao().getByTripId(id)).length;

      var recorded = 1;
      for (final step in tour) {
        await step();

        // Panning and pinching between each change, which is what the map
        // feeds back into the resolver.
        settings.setZoom(9);
        settings.setZoom(16);

        await trips.recordPoint(
          fix(second: 4 + recorded * 2, north: 40.0 * recorded),
        );
        recorded++;

        expect(trips.isRecording, isTrue);
        expect(trips.currentTripId, id);
      }

      await trips.finishTrip(endPoint: fix(second: 40, north: 300));

      // One unbroken trip that kept collecting fixes throughout. Not an exact
      // count: the location filter legitimately drops some, and asserting on
      // its judgement here would make this a test of the filter.
      final stored = await LocationPointDao().getByTripId(id);
      expect(stored.length, greaterThan(before));

      // The same trip that started, closed once. A provider switch that
      // restarted recording would show up here as a second trip id.
      expect((await TripDao().getById(id))!.endTime, isNotNull);
      expect(trips.isRecording, isFalse);
    });

    test('an import failing mid-recording changes nothing', () async {
      final id = await startTrip();
      await trips.recordPoint(fix(second: 2, north: 40));

      // A file the user picked that turns out to be a Garmin map.
      final bytes = List<int>.filled(512, 0);
      bytes.setRange(0x10, 0x16, 'DSKIMG'.codeUnits);
      await File(p.join(incoming.path, 'g.img')).writeAsBytes(bytes);

      final map = await offline.import(
        await offline.inspect(p.join(incoming.path, 'g.img')),
      );

      expect(map, isNull);
      expect(trips.isRecording, isTrue);
      expect(trips.currentTripId, id);

      await trips.recordPoint(fix(second: 5, north: 100));
      await trips.finishTrip(endPoint: fix(second: 8, north: 160));

      expect((await LocationPointDao().getByTripId(id)), isNotEmpty);
    });

    test('a successful import mid-recording changes nothing either', () async {
      final id = await startTrip();
      await trips.recordPoint(fix(second: 2, north: 40));

      await writeMbTiles(p.join(incoming.path, 'ok.mbtiles'));
      await offline.import(
        await offline.inspect(p.join(incoming.path, 'ok.mbtiles')),
      );

      expect(trips.isRecording, isTrue);
      expect(trips.currentTripId, id);

      await trips.finishTrip(endPoint: fix(second: 8, north: 160));
      expect((await TripDao().getById(id))!.endTime, isNotNull);
    });

    test('deleting every offline map mid-recording changes nothing', () async {
      await writeMbTiles(p.join(incoming.path, 'a.mbtiles'));
      await offline.import(
        await offline.inspect(p.join(incoming.path, 'a.mbtiles')),
      );

      final id = await startTrip();
      await trips.recordPoint(fix(second: 2, north: 40));

      await offline.deleteAll();
      settings.setOfflineMaps(offline.maps);

      expect(trips.isRecording, isTrue);

      await trips.recordPoint(fix(second: 5, north: 100));
      await trips.finishTrip(endPoint: fix(second: 8, north: 160));

      expect(
        (await LocationPointDao().getByTripId(id)).length,
        greaterThanOrEqualTo(2),
      );
    });
  });

  group('a whole drive with no network at all', () {
    test('records, detects stops, saves, and analyses', () async {
      // Airplane mode, from the recorder's point of view: it never asks about
      // the network, so there is nothing to simulate beyond leaving the map
      // completely unconfigured.
      await settings.setSourceMode(MapSourceMode.offline);
      settings.setOfflineMaps(const []);
      expect(settings.config.isUsable, isFalse);

      final id = await startTrip();

      // Drive.
      for (var i = 1; i <= 5; i++) {
        await trips.recordPoint(fix(second: i * 3, north: i * 60));
      }

      // Park, for longer than the stop threshold.
      for (var i = 0; i <= 200; i += 10) {
        await trips.recordPoint(
          fix(second: 20 + i.toDouble(), north: 300, speed: 0),
        );
      }

      await trips.finishTrip(endPoint: fix(second: 240, north: 300, speed: 0));

      final trip = await TripDao().getById(id);
      final route = await LocationPointDao().getByTripId(id);
      final stops = await StopDao().forTrip(id);

      expect(trip!.endTime, isNotNull);
      expect(route.length, greaterThanOrEqualTo(4));
      expect(
        stops,
        isNotEmpty,
        reason: 'stop detection must not depend on a map',
      );

      // Trip Details opens with no network: the analyzer reads rows, never
      // the network, and never the map.
      final analysis = TripAnalyzer().analyze(trip: trip, route: route);
      expect(analysis.totalDistance, greaterThan(0));
      expect(analysis.totalDuration.inSeconds, greaterThan(0));
    });
  });

  group('the map layer never reaches into recording', () {
    test('resolving an offline config touches no trip state', () async {
      await writeMbTiles(p.join(incoming.path, 'x.mbtiles'));
      final map = await offline.import(
        await offline.inspect(p.join(incoming.path, 'x.mbtiles')),
      );
      settings.setOfflineMaps(offline.maps);
      await settings.setSourceMode(MapSourceMode.offline);

      final id = await startTrip();

      // Every read a map widget performs during a frame.
      for (var i = 0; i < 20; i++) {
        settings.config;
        settings.offlineConfig;
        settings.activeOfflineMap;
        settings.onlineConfig;
        settings.offlineHasNetworkFallback;
        settings.maxNativeZoom;
        OfflineMapSelection.rank(maps: offline.maps);
      }

      expect(trips.isRecording, isTrue);
      expect(trips.currentTripId, id);
      expect(settings.config.offlineMapId, map!.id);
    });

    test('nothing in the offline layer mentions the recorder', () async {
      // A structural check, cheap to keep and hard to violate by accident: if
      // any of these ever imports TripService, this test fails in review long
      // before a drive is lost. The list grows with the layer — the vector
      // renderer and its style handling are held to the same rule as the
      // readers were.
      const files = [
        'lib/services/offline_map_service.dart',
        'lib/core/offline/offline_tile_source.dart',
        'lib/core/offline/mbtiles_source.dart',
        'lib/core/offline/pmtiles_source.dart',
        'lib/core/offline/map_file_inspector.dart',
        'lib/core/offline/offline_map_selection.dart',
        'lib/core/offline/vector/vector_schema.dart',
        'lib/core/offline/vector/map_style_sheet.dart',
        'lib/core/offline/vector/bundled_styles.dart',
        'lib/screens/shared/local_vector_tile_provider.dart',
        'lib/screens/shared/offline_tile_provider.dart',
      ];

      for (final path in files) {
        final source = await File(path).readAsString();

        for (final forbidden in const [
          'TripService',
          'LocationService',
          'StopDetector',
          'TripAnalyzer',
          'LocationFilter',
        ]) {
          expect(
            source,
            isNot(contains(forbidden)),
            reason: '$path must not know about $forbidden',
          );
        }
      }
    });

    test('and the recorder knows nothing about maps', () async {
      final tripSource = await File(
        'lib/services/trip/trip_service.dart',
      ).readAsString();

      expect(tripSource, isNot(contains('OfflineMap')));
      expect(tripSource, isNot(contains('MapSettingsService')));
      expect(tripSource, isNot(contains('MapProvider')));

      // And no part of the recording pipeline pulled in the vector renderer.
      for (final path in const [
        'lib/services/trip/trip_service.dart',
        'lib/services/trip/stop_detector.dart',
        'lib/services/location_service.dart',
      ]) {
        final source = await File(path).readAsString();
        expect(source, isNot(contains('vector_map_tiles')));
        expect(source, isNot(contains('vector_tile_renderer')));
      }
    });

    test('a vector map failing mid-recording changes nothing', () async {
      await writeVectorMbTiles(
        p.join(incoming.path, 'v.mbtiles'),
        bounds: '55.0,24.8,55.6,25.4',
      );
      final map = await offline.import(
        await offline.inspect(p.join(incoming.path, 'v.mbtiles')),
      );
      settings.setOfflineMaps(offline.maps);
      settings.setLocation(LatLng(25.2, 55.3));
      await settings.setSourceMode(MapSourceMode.offline);

      final id = await startTrip();
      await trips.recordPoint(fix(second: 2, north: 40));
      expect(settings.config.isVector, isTrue);

      // Every way a vector basemap can fail, one after another.
      final breakages = <String, Future<void> Function()>{
        'the style is cleared, leaving geometry with no appearance': () =>
            offline.setStyle(map!.id!, styleId: null, styleJson: '{}'),
        'the archive file is deleted underneath us': () async {
          await File(map!.path).delete();
          await offline.verifyAll();
          settings.setOfflineMaps(offline.maps);
        },
        'nothing is registered at all': () async =>
            settings.setOfflineMaps(const []),
      };

      for (final entry in breakages.entries) {
        await entry.value();
        settings.setOfflineMaps(offline.maps);

        expect(trips.isRecording, isTrue, reason: entry.key);
        expect(trips.currentTripId, id, reason: entry.key);
      }

      await trips.recordPoint(fix(second: 8, north: 160));
      await trips.finishTrip(endPoint: fix(second: 12, north: 240));

      expect((await TripDao().getById(id))!.endTime, isNotNull);
      expect(await LocationPointDao().getByTripId(id), isNotEmpty);
    });
  });
}
