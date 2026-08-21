import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/database/dao/location_point_dao.dart';
import 'package:car_tracker/database/dao/trip_dao.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/screens/shared/app_tile_layer.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_database.dart';

/// Proves the map and the recorder do not touch each other.
///
/// The two are wired together on screen and nowhere else: a provider that
/// cannot draw is a blank rectangle, and a recording that is running keeps
/// running through it. Worth asserting directly, because the failure it guards
/// against — a lost drive because a tile server was down — is the one failure
/// this app cannot recover from.
final DateTime t0 = DateTime.utc(2026, 8, 20, 9, 0, 0);

LocationPoint fix({int second = 0, double north = 0}) {
  return LocationPoint(
    latitude: north / 111190.0,
    longitude: 0,
    altitude: 10,
    speed: 12,
    bearing: 0,
    accuracy: 5,
    timestamp: t0.add(Duration(seconds: second)),
  );
}

late MapSettingsService settings;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late int vehicleId;

  setUpAll(() async {
    await useIsolatedDatabase('map_tracking_isolation');
    vehicleId = (await VehicleService.instance.createVehicle(
      const Vehicle(name: 'Camry'),
    ))!;
  });

  setUp(() async {
    settings = MapSettingsService.withStore(InMemorySettingsStore());
    await settings.load();
  });

  test('a recording is untouched by every provider and style change', () async {
    final service = TripService.instance;

    await service.startTrip(
      name: 'Commute',
      startPoint: fix(),
      vehicleId: vehicleId,
    );
    final tripId = service.currentTripId;

    await service.recordPoint(fix(second: 2, north: 40));

    // Every state the map can be in, including the two broken ones.
    final states = <Future<void> Function()>[
      () => settings.setKind(MapProviderKind.maptiler), // no key: unusable
      () => settings.setStyle(MapStyle.satellite),
      () => settings.setStyle(MapStyle.dark),
      () => settings.setKind(MapProviderKind.custom), // no URL: unusable
      () =>
          settings.setCustom(const CustomProviderSettings(tileUrl: 'nonsense')),
      () => settings.setKind(MapProviderKind.openStreetMap),
    ];

    for (final change in states) {
      await change();

      expect(
        service.isRecording,
        isTrue,
        reason: 'the map changed and the recording stopped',
      );
      expect(service.currentTripId, tripId, reason: 'a second trip appeared');
    }

    // And fixes still arrive and are still kept afterwards.
    await service.recordPoint(fix(second: 4, north: 80));
    await service.recordPoint(fix(second: 6, north: 120));

    await service.finishTrip(endPoint: fix(second: 8, north: 160));

    final stored = await LocationPointDao().getByTripId(tripId!);
    expect(stored.length, greaterThanOrEqualTo(3));

    final trip = await TripDao().getById(tripId);
    expect(trip!.endTime, isNotNull);
  });

  test('an unusable provider is a blank map, not an exception', () async {
    await settings.setKind(MapProviderKind.maptiler);

    // Nothing here throws, and nothing here has a URL to hand a tile layer.
    expect(settings.config.isUsable, isFalse);
    expect(settings.config.tileUrl, isEmpty);
    expect(settings.config.problem, isNotNull);
  });

  testWidgets('the tile layer contributes nothing when it cannot draw', (
    tester,
  ) async {
    await settings.setKind(MapProviderKind.maptiler);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              AppTileLayer(settings: settings),
              MapProviderNotice(settings: settings),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    // Contributes no layer at all rather than a TileLayer with an empty URL,
    // which is what would actually throw inside a map.
    expect(
      tester
          .widget<SizedBox>(
            find.descendant(
              of: find.byType(AppTileLayer),
              matching: find.byType(SizedBox),
            ),
          )
          .width,
      0,
    );

    // The explanation says which half of the app is affected, because the
    // other half is the one that matters.
    expect(find.text('Recording is unaffected.'), findsOneWidget);
    expect(find.text(MapProviderProblem.missingApiKey.message), findsOneWidget);

    // Never the key, and never the URL that would carry it.
    expect(find.textContaining('key='), findsNothing);
  });
}
