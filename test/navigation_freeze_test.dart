import 'dart:io';

import 'package:car_tracker/core/navigation/coordinate_parser.dart';
import 'package:car_tracker/core/navigation/navigation_availability.dart';
import 'package:car_tracker/core/navigation/navigation_state.dart';
import 'package:car_tracker/core/navigation/route_preferences.dart';
import 'package:car_tracker/core/navigation/route_models.dart';
import 'package:car_tracker/core/navigation/routing_capabilities.dart';
import 'package:car_tracker/core/navigation/routing_provider.dart';
import 'package:car_tracker/core/navigation/trip_type.dart';
import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/database/tables/trips_table.dart';
import 'package:car_tracker/database/tables/vehicles_table.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/navigation_metadata.dart';
import 'package:car_tracker/providers/theme_provider.dart';
import 'package:car_tracker/screens/home/home_mode.dart';
import 'package:car_tracker/screens/home/navigation/navigation_card.dart';
import 'package:car_tracker/screens/home/navigation/navigation_search.dart';
import 'package:car_tracker/screens/home/navigation/route_preview_sheet.dart';
import 'package:car_tracker/screens/home/navigation/speed_limit_badge.dart';
import 'package:car_tracker/screens/home/widgets/home_mode_selector.dart';
import 'package:car_tracker/screens/settings/settings_screen.dart';
import 'package:car_tracker/screens/settings/widgets/navigation_section.dart';
import 'package:car_tracker/services/navigation/navigation_controller.dart';
import 'package:car_tracker/services/navigation/navigation_services.dart';
import 'package:car_tracker/services/navigation/routing_settings_service.dart';
import 'package:car_tracker/services/navigation/valhalla_routing_provider.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

LocationPoint fix(LatLng point) => LocationPoint(
  latitude: point.latitude,
  longitude: point.longitude,
  altitude: 10,
  speed: 15,
  bearing: 90,
  accuracy: 5,
  timestamp: DateTime(2026, 1, 1, 10),
);

/// V1.0 ships Navigation frozen: implemented, retained, tested, and closed to
/// the user.
///
/// Two separate claims, and this file keeps them apart because they can fail
/// independently:
///
///  * **the freeze holds** — nothing in the shipped UI reaches Navigation;
///  * **nothing was deleted to achieve it** — the implementation, the models,
///    the database columns and the persisted trips all survive, so the
///    feature can be turned back on rather than rebuilt.

/// Settings on a viewport tall enough to build every section.
///
/// Settings is a [ListView], which does not build children below the fold.
/// On a default 800pt viewport an assertion that the Navigation section is
/// absent would pass whether it was hidden or merely scrolled out of sight,
/// which is not the claim being made.
Future<void> pumpSettings(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390 * 3, 3000 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => ThemeProvider(),
      child: const MaterialApp(home: SettingsScreen()),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// A routing backend that records what it was asked for and answers nothing.
class CountingRouting implements RoutingProvider {
  int routeCalls = 0;
  int alternativeCalls = 0;

  @override
  RoutingCapabilities get capabilities => RoutingCapabilities.none;

  @override
  String get name => 'Counting';

  @override
  bool get isConfigured => true;

  @override
  Future<RouteResult> calculateRoute(RouteRequest request) {
    routeCalls++;
    throw const RoutingFailure(RoutingProblem.notConfigured);
  }

  @override
  Future<RouteResult> calculateAlternatives(
    RouteRequest request, {
    int limit = 3,
  }) {
    alternativeCalls++;
    throw const RoutingFailure(RoutingProblem.notConfigured);
  }

  @override
  void cancel() {}

  @override
  void dispose() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDown(NavigationAvailability.reset);

  group('the freeze holds', () {
    test('Navigation is off by default', () {
      // The shipped value. Every other test in this suite that wants
      // Navigation has to ask for it, which is what makes this meaningful.
      expect(NavigationAvailability.isEnabled, isFalse);
      expect(HomeMode.selectable, [HomeMode.tracker]);
      expect(HomeMode.hasChoice, isFalse);
    });

    testWidgets('Settings has no Navigation section', (tester) async {
      await pumpSettings(tester);

      // Hidden outright rather than shown disabled: a greyed-out row for a
      // feature with no way in is a worse answer than no row.
      expect(find.byType(NavigationSection), findsNothing);
      expect(find.text('Navigation'), findsNothing);

      // The sections either side of where it used to sit are untouched, and
      // rendered — which is also what proves the viewport was tall enough for
      // the absence above to mean anything. Section headers are upper-cased.
      expect(find.text('Maps'), findsOneWidget);
      expect(find.text('Tracking'), findsOneWidget);
    });

    testWidgets('Settings shows the Navigation section once unfrozen', (
      tester,
    ) async {
      NavigationAvailability.enableForTesting();

      await pumpSettings(tester);

      // The other half of the previous test: the section is hidden by the
      // flag, not by having been removed.
      expect(find.byType(NavigationSection), findsOneWidget);
    });

    testWidgets('the mode selector renders nothing to choose', (tester) async {
      // Pumped directly, so this is about the control rather than about Home
      // declining to place it.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeModeSelector(mode: HomeMode.tracker, onChanged: (_) {}),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Tracker'), findsOneWidget);
      expect(find.text('Navigation'), findsNothing);
    });
  });

  group('nothing routes on its own', () {
    test('a controller with no destination never calls the router', () async {
      final router = CountingRouting();

      final controller = NavigationController(routingProvider: () => router);
      addTearDown(controller.dispose);

      // The whole V1.0 tracker session, as far as navigation is concerned:
      // fixes arrive and nothing else happens.
      for (var i = 0; i < 50; i++) {
        controller.onLocation(
          fix(LatLng(25.2048 + i * 0.0001, 55.2708 + i * 0.0001)),
        );
      }

      // Not "the provider was never built" — disposing the controller
      // legitimately reaches it to cancel anything outstanding. The claim is
      // that no route was ever asked for.
      expect(router.routeCalls, 0);
      expect(router.alternativeCalls, 0);
      expect(controller.session.phase, NavigationPhase.idle);
      expect(controller.session.showsRoute, isFalse);
      expect(controller.session.hasDestination, isFalse);
    });

    test('a fresh install has no routing endpoint to call', () async {
      final settings = RoutingSettingsService.withStore(
        InMemorySettingsStore(),
      );
      await settings.load();

      // Nothing to send a request to even if something tried: no public demo
      // server is wired in as a default.
      expect(settings.kind, RoutingProviderKind.none);
      expect(settings.endpoint, isEmpty);

      final services = NavigationServices(routing: settings);
      addTearDown(services.dispose);

      expect(services.routing.isConfigured, isFalse);
      expect(services.routing.capabilities, RoutingCapabilities.none);
    });
  });

  group('nothing was deleted to achieve it', () {
    test('every navigation source file is still here', () {
      const files = [
        'lib/core/navigation/arrival_detector.dart',
        'lib/core/navigation/coordinate_parser.dart',
        'lib/core/navigation/geocoding_provider.dart',
        'lib/core/navigation/navigation_state.dart',
        'lib/core/navigation/off_route_detector.dart',
        'lib/core/navigation/polyline_codec.dart',
        'lib/core/navigation/route_models.dart',
        'lib/core/navigation/route_preferences.dart',
        'lib/core/navigation/route_progress_matcher.dart',
        'lib/core/navigation/routing_capabilities.dart',
        'lib/core/navigation/routing_provider.dart',
        'lib/core/navigation/trip_type.dart',
        'lib/models/navigation_metadata.dart',
        'lib/screens/home/navigation/maneuver_icon.dart',
        'lib/screens/home/navigation/navigation_card.dart',
        'lib/screens/home/navigation/navigation_format.dart',
        'lib/screens/home/navigation/navigation_route_layer.dart',
        'lib/screens/home/navigation/navigation_search.dart',
        'lib/screens/home/navigation/route_preview_sheet.dart',
        'lib/screens/home/navigation/speed_limit_badge.dart',
        'lib/screens/settings/widgets/navigation_section.dart',
        'lib/services/navigation/maptiler_geocoding_provider.dart',
        'lib/services/navigation/navigation_controller.dart',
        'lib/services/navigation/navigation_services.dart',
        'lib/services/navigation/routing_settings_service.dart',
        'lib/services/navigation/valhalla_routing_provider.dart',
      ];

      for (final path in files) {
        final file = File(path);
        expect(file.existsSync(), isTrue, reason: '$path is gone');
        expect(file.lengthSync(), greaterThan(200), reason: '$path is a stub');
      }
    });

    test('the models and widgets are still constructible', () {
      // Presence on disk is not the same as still compiling. Referencing each
      // type here is what makes the analyzer prove the second claim.
      expect(TripType.values, contains(TripType.navigation));
      expect(NavigationPhase.values, contains(NavigationPhase.navigating));
      expect(RoutePriority.values, isNotEmpty);
      expect(CoordinateParser.parse('25.2048, 55.2708'), isNotNull);

      const metadata = NavigationMetadata(
        destination: LatLng(25.2, 55.2),
        destinationName: 'Somewhere',
        plannedDistance: 1000,
        plannedDuration: 600,
      );
      expect(metadata.destinationName, 'Somewhere');
      expect(metadata.rerouteCount, 0);

      // Type literals rather than instances: naming each one is what makes
      // the analyzer prove the guidance widgets still compile, which is the
      // claim. Their behaviour is covered by navigation_ui_test.
      for (final type in <Type>[
        NavigationCard,
        NavigationSearchField,
        RoutePreviewSheet,
        SpeedLimitBadge,
        ValhallaRoutingProvider,
        NavigationServices,
        NavigationController,
      ]) {
        expect(type, isNotNull);
      }
    });

    test('the navigation columns are still in the schema', () async {
      final db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 1,
          singleInstance: false,
          onCreate: (db, _) => db.execute(TripsTable.createTable),
        ),
      );
      addTearDown(db.close);

      final info = await db.rawQuery(
        'PRAGMA table_info(${DatabaseConstants.tripsTable})',
      );
      final columns = {for (final row in info) row['name'] as String};

      // Retained so a resumed Navigation reads the trips recorded before it
      // was frozen, and so the v12 migration never has to run a second time.
      expect(
        columns,
        containsAll(<String>[
          DatabaseConstants.tripType,
          DatabaseConstants.tripDestinationLatitude,
          DatabaseConstants.tripDestinationLongitude,
          DatabaseConstants.tripDestinationName,
          DatabaseConstants.tripPlannedDistance,
          DatabaseConstants.tripPlannedDuration,
          DatabaseConstants.tripFinalPlannedDistance,
          DatabaseConstants.tripFinalPlannedDuration,
          DatabaseConstants.tripRerouteCount,
        ]),
      );
    });

    test('a trip recorded by V1.0 is a tracking trip', () async {
      final db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 1,
          singleInstance: false,
          onCreate: (db, _) async {
            await db.execute(VehiclesTable.createTable);
            await db.execute(TripsTable.createTable);
          },
        ),
      );
      addTearDown(db.close);

      final vehicleId = await db.insert(DatabaseConstants.vehiclesTable, {
        DatabaseConstants.vehicleName: 'Camry',
      });

      // The columns are nullable and the type defaults, so a V1.0 recording —
      // which names none of them — lands as tracking without the recorder
      // having to know navigation exists.
      final id = await db.insert(DatabaseConstants.tripsTable, {
        DatabaseConstants.tripName: 'A drive',
        DatabaseConstants.tripVehicleId: vehicleId,
        DatabaseConstants.tripStartTime: DateTime(
          2026,
          8,
          20,
        ).toIso8601String(),
        DatabaseConstants.tripCreatedAt: DateTime(
          2026,
          8,
          20,
        ).toIso8601String(),
        DatabaseConstants.tripStartLatitude: 25.2048,
        DatabaseConstants.tripStartLongitude: 55.2708,
      });

      final row = (await db.query(
        DatabaseConstants.tripsTable,
        where: '${DatabaseConstants.tripId} = ?',
        whereArgs: [id],
      )).single;

      expect(row[DatabaseConstants.tripType], TripType.tracking.name);
      expect(row[DatabaseConstants.tripDestinationName], isNull);
      expect(row[DatabaseConstants.tripRerouteCount], anyOf(isNull, 0));
    });
  });
}
