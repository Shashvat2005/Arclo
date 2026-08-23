import 'dart:io';

import 'package:car_tracker/core/navigation/geocoding_provider.dart';
import 'package:car_tracker/core/navigation/navigation_state.dart';
import 'package:car_tracker/core/navigation/route_models.dart';
import 'package:car_tracker/core/navigation/routing_capabilities.dart';
import 'package:car_tracker/core/navigation/routing_provider.dart';
import 'package:car_tracker/core/navigation/trip_type.dart';
import 'package:car_tracker/core/orientation/map_orientation.dart';
import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/database/dao/location_point_dao.dart';
import 'package:car_tracker/database/dao/stop_dao.dart';
import 'package:car_tracker/database/dao/trip_dao.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/services/navigation/navigation_controller.dart';
import 'package:car_tracker/services/trip/trip_analyzer.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'support/route_fixtures.dart';
import 'support/test_database.dart';

const _distance = Distance();

/// A routing backend that can be broken on demand.
class BreakableRouting implements RoutingProvider {
  BreakableRouting(this.route);

  RouteAlternative route;
  RoutingFailure? failure;
  int calls = 0;

  @override
  RoutingCapabilities get capabilities => const RoutingCapabilities(
    travelModes: {TravelMode.walking, TravelMode.cycling, TravelMode.car},
    priorities: {},
    avoidances: {},
  );

  @override
  String get name => 'Breakable';

  @override
  bool get isConfigured => true;

  @override
  Future<RouteResult> calculateRoute(RouteRequest request) async {
    calls++;
    final problem = failure;
    if (problem != null) throw problem;
    return RouteResult(request: request, routes: [route]);
  }

  @override
  Future<RouteResult> calculateAlternatives(
    RouteRequest request, {
    int limit = 3,
  }) => calculateRoute(request);

  @override
  void cancel() {}

  @override
  void dispose() {}
}

late List<LatLng> line;
late BreakableRouting routing;
late NavigationController navigation;
late TripService trips;
late int vehicleId;

LocationPoint fixAt(LatLng point, {double speed = 15, int second = 0}) {
  return LocationPoint(
    latitude: point.latitude,
    longitude: point.longitude,
    altitude: 10,
    speed: speed,
    bearing: 90,
    accuracy: 5,
    timestamp: DateTime(2026, 1, 1, 10, 0, second),
  );
}

/// The things a file must not reference, named both ways.
///
/// An import path is lower-case — `services/location_service.dart` — while
/// the type is not, so checking only for `LocationService` misses the import
/// that would actually open a second stream. An earlier version of this test
/// did exactly that and passed with the import in place.
const Map<String, List<String>> forbiddenReferences = {
  'LocationService': ['LocationService', 'location_service.dart'],
  'Geolocator': ['Geolocator', 'package:geolocator'],
  'TripService': ['TripService', 'trip/trip_service.dart'],
  'StopDetector': ['StopDetector', 'stop_detector.dart'],
  'TripAnalyzer': ['TripAnalyzer', 'trip_analyzer.dart'],
  'RoutingProvider': ['RoutingProvider', 'routing_provider.dart'],
  'GeocodingProvider': ['GeocodingProvider', 'geocoding_provider.dart'],
  'NavigationController': [
    'NavigationController',
    'navigation_controller.dart',
  ],
  'RoutingSettingsService': [
    'RoutingSettingsService',
    'routing_settings_service.dart',
  ],
  'MapSettingsService': ['MapSettingsService', 'map_settings_service.dart'],
  'MapProviderKind': ['MapProviderKind', 'map/map_provider.dart'],
  'OfflineMap': ['OfflineMap', 'offline_map'],
  'AppTileLayer': ['AppTileLayer', 'app_tile_layer.dart'],
};

/// Asserts that [path] references none of [names].
Future<void> expectNoReference(String path, List<String> names) async {
  final source = await codeOf(path);

  for (final name in names) {
    for (final spelling in forbiddenReferences[name] ?? [name]) {
      expect(
        source,
        isNot(contains(spelling)),
        reason: '$path must not reference $name (found "$spelling")',
      );
    }
  }
}

/// A file's code, with its prose removed.
///
/// Structural tests are about what a file *references*, not what it talks
/// about. Several of these files explain at length why they do not touch
/// LocationService or TripService, and a naive substring search would fail on
/// exactly the comments that document the rule being enforced.
Future<String> codeOf(String path) async {
  final source = await File(path).readAsString();

  return source
      .split('\n')
      .where((line) => !line.trimLeft().startsWith('//'))
      .join('\n');
}

/// One fix through the real pipeline, in the order Home uses.
///
/// The recorder first, guidance second, from the same object. This ordering is
/// the architecture: there is one stream, TripService owns the recording, and
/// navigation is handed what the recorder already saw.
Future<void> feed(LocationPoint point) async {
  await trips.recordPoint(point);
  navigation.onLocation(point);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => useIsolatedDatabase('navigation_isolation'));

  setUp(() async {
    line = straightLine(count: 21, spacing: 100);
    routing = BreakableRouting(routeFrom(line, stepCount: 2, duration: 600));

    navigation = NavigationController(routingProvider: () => routing);
    trips = TripService.instance;

    vehicleId = (await VehicleService.instance.createVehicle(
      const Vehicle(name: 'Camry'),
    ))!;
  });

  tearDown(() async {
    if (trips.isRecording) await trips.discardCurrentTrip();
    navigation.dispose();
  });

  group('structural: exactly one location stream', () {
    test('the navigation controller never creates one', () async {
      // The rule the whole design rests on. A controller with its own
      // subscription would double the GPS load, halve the battery life, and
      // give two slightly different answers about where the vehicle is.
      await expectNoReference(
        'lib/services/navigation/navigation_controller.dart',
        ['LocationService', 'Geolocator'],
      );
    });

    test('and neither does anything else in the navigation layer', () async {
      const files = [
        'lib/core/navigation/routing_provider.dart',
        'lib/core/navigation/geocoding_provider.dart',
        'lib/core/navigation/route_progress_matcher.dart',
        'lib/core/navigation/off_route_detector.dart',
        'lib/core/navigation/arrival_detector.dart',
        'lib/core/navigation/navigation_state.dart',
        'lib/services/navigation/valhalla_routing_provider.dart',
        'lib/services/navigation/maptiler_geocoding_provider.dart',
        'lib/services/navigation/routing_settings_service.dart',
        'lib/services/navigation/navigation_services.dart',
      ];

      for (final path in files) {
        await expectNoReference(path, ['LocationService', 'Geolocator']);
      }
    });

    test('only one file in the app opens the GPS stream at all', () async {
      final lib = Directory('lib');
      final openers = <String>[];

      await for (final entity in lib.list(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;

        final source = await entity.readAsString();
        if (source.contains('Geolocator.getPositionStream')) {
          openers.add(entity.path);
        }
      }

      // If this ever becomes two, the app has two ideas of where it is.
      expect(openers, ['lib/services/location_service.dart']);
    });
  });

  group('structural: routing knows nothing about recording', () {
    test('no routing provider touches TripService', () async {
      for (final path in const [
        'lib/core/navigation/routing_provider.dart',
        'lib/services/navigation/valhalla_routing_provider.dart',
        'lib/services/navigation/navigation_services.dart',
      ]) {
        await expectNoReference(path, [
          'TripService',
          'StopDetector',
          'TripAnalyzer',
        ]);
      }
    });

    test('the navigation controller cannot end a trip', () async {
      // Starting, finishing and discarding belong to TripService. Two things
      // that both believe they can end a drive is how a drive gets lost.
      const path = 'lib/services/navigation/navigation_controller.dart';

      await expectNoReference(path, ['TripService']);

      final source = await codeOf(path);
      expect(source, isNot(contains('finishTrip')));
      expect(source, isNot(contains('startTrip')));
      expect(source, isNot(contains('discardCurrentTrip')));
    });

    test('the recorder knows nothing about routing', () async {
      await expectNoReference('lib/services/trip/trip_service.dart', [
        'RoutingProvider',
        'NavigationController',
        'GeocodingProvider',
      ]);

      final source = await codeOf('lib/services/trip/trip_service.dart');
      expect(source, isNot(contains('Valhalla')));
    });
  });

  group('structural: the map and the router are separate systems', () {
    test('routing reads no map configuration', () async {
      for (final path in const [
        'lib/services/navigation/valhalla_routing_provider.dart',
        'lib/services/navigation/routing_settings_service.dart',
        'lib/core/navigation/routing_provider.dart',
      ]) {
        // A user drawing an offline archive while routing through a server is
        // an ordinary combination, and stays one only while neither layer
        // reads the other's settings.
        await expectNoReference(path, [
          'MapSettingsService',
          'MapProviderKind',
          'OfflineMap',
          'AppTileLayer',
        ]);
      }
    });

    test('the map layer reads no routing configuration', () async {
      for (final path in const [
        'lib/core/map/map_provider.dart',
        'lib/services/map_settings_service.dart',
        'lib/screens/shared/app_tile_layer.dart',
      ]) {
        await expectNoReference(path, [
          'RoutingProvider',
          'RoutingSettingsService',
          'NavigationController',
        ]);
      }
    });
  });

  group('orientation is the one the app already had', () {
    test('a recording is never turned by the phone compass', () {
      final orientation = MapOrientationController()
        ..setUseMode(MapUseMode.navigation)
        ..setTracking(true)
        ..updateCompass(270);

      // Navigation always records, and a recording is course-up or north-up
      // and never phone-up. The handset moves around the cabin — picked up,
      // put in a cradle, handed over — and none of that is the car turning.
      expect(orientation.source, OrientationSource.north);

      orientation.updateMovement(
        bearingDegrees: 90,
        speed: 15,
        at: DateTime.now(),
      );

      expect(orientation.source, OrientationSource.movement);
      expect(orientation.headingUp, closeTo(90, 0.001));

      orientation.dispose();
    });

    test('panning releases follow, and recentring restores it', () {
      final orientation = MapOrientationController()
        ..setUseMode(MapUseMode.navigation)
        ..setTracking(true)
        ..updateMovement(
          bearingDegrees: 90,
          speed: 15,
          at: DateTime.now(),
        );

      orientation.stopFollowing();
      expect(orientation.source, OrientationSource.manual);
      // Null means "the camera belongs to the user"; turning it under them
      // would fight the gesture.
      expect(orientation.mapRotation, isNull);

      orientation.recenter();
      expect(orientation.source, OrientationSource.movement);
      expect(orientation.mapRotation, isNotNull);

      orientation.dispose();
    });

    test('navigation introduced no second orientation system', () async {
      final lib = Directory('lib');
      final rotators = <String>[];

      await for (final entity in lib.list(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        if (entity.path.endsWith('map_orientation.dart')) continue;

        final source = await entity.readAsString();
        if (source.contains('class ') &&
            source.contains('OrientationController') &&
            !source.contains('MapOrientationController')) {
          rotators.add(entity.path);
        }
      }

      expect(rotators, isEmpty);
    });
  });

  group('recording survives everything navigation can do', () {
    Future<int> startNavigationTrip() async {
      await trips.startTrip(
        name: 'Nav',
        startPoint: fixAt(line.first),
        vehicleId: vehicleId,
        type: TripType.navigation,
      );

      await navigation.setDestination(
        GeoPlace(title: 'DTU', coordinate: line.last),
        origin: line.first,
      );
      navigation.start();

      return trips.currentTripId!;
    }

    test('routing failing mid-drive never stops the recording', () async {
      final id = await startNavigationTrip();

      for (var i = 1; i <= 5; i++) {
        await feed(fixAt(line[i], second: i * 2));
      }

      // Every way routing can fail, one after another, while driving.
      final breakages = <String, void Function()>{
        'the server is unreachable': () =>
            routing.failure = const RoutingFailure(
              RoutingProblem.serverUnavailable,
            ),
        'it is rate limiting us': () =>
            routing.failure = const RoutingFailure(RoutingProblem.rateLimited),
        'there is no connection at all': () =>
            routing.failure = const RoutingFailure(RoutingProblem.offline),
        'it answers with nonsense': () =>
            routing.failure = const RoutingFailure(
              RoutingProblem.malformedResponse,
            ),
      };

      var second = 12;
      for (final entry in breakages.entries) {
        entry.value();

        // Drive off the route, hard enough to trigger a reroute that fails.
        for (var i = 0; i < 8; i++) {
          await feed(
            fixAt(_distance.offset(line[6], 400, 0), second: second += 2),
          );
        }
        await Future<void>.delayed(Duration.zero);

        expect(trips.isRecording, isTrue, reason: entry.key);
        expect(trips.currentTripId, id, reason: entry.key);
      }

      await trips.finishTrip(endPoint: fixAt(line.last, second: 200));

      final stored = await LocationPointDao().getByTripId(id);
      expect(stored, isNotEmpty);
      expect((await TripDao().getById(id))!.endTime, isNotNull);
    });

    test('a whole navigation drive with no routing at all', () async {
      routing.failure = const RoutingFailure(RoutingProblem.notConfigured);

      await trips.startTrip(
        name: 'No routing',
        startPoint: fixAt(line.first),
        vehicleId: vehicleId,
        type: TripType.navigation,
      );
      final id = trips.currentTripId!;

      await navigation.setDestination(
        GeoPlace(title: 'DTU', coordinate: line.last),
        origin: line.first,
      );

      // Routing said no. Everything else carries on.
      expect(navigation.phase, NavigationPhase.failed);

      for (var i = 1; i < 10; i++) {
        await feed(fixAt(line[i], second: i * 3));
      }
      for (var i = 0; i <= 200; i += 10) {
        await feed(fixAt(line[10], speed: 0, second: 40 + i));
      }

      await trips.finishTrip(endPoint: fixAt(line[10], speed: 0, second: 260));

      final trip = await TripDao().getById(id);
      final route = await LocationPointDao().getByTripId(id);
      final stops = await StopDao().forTrip(id);

      expect(trip!.endTime, isNotNull);
      expect(route, isNotEmpty);
      expect(stops, isNotEmpty, reason: 'stop detection is unaffected');

      final analysis = TripAnalyzer().analyze(trip: trip, route: route);
      expect(analysis.totalDistance, greaterThan(0));
    });

    test('rerouting never starts a second trip', () async {
      final id = await startNavigationTrip();
      final before = (await TripDao().getAll()).map((t) => t.id).toSet();

      for (var i = 0; i < 10; i++) {
        await feed(
          fixAt(_distance.offset(line[8], 400, 0), second: 20 + i * 2),
        );
      }
      await Future<void>.delayed(Duration.zero);

      // At least one — this fake hands back the same route however far the
      // vehicle has strayed, so it stays off the replacement too. How often
      // rerouting fires is settled in navigation_controller_test; what
      // matters here is that none of it touched the recording.
      expect(navigation.session.rerouteCount, greaterThanOrEqualTo(1));
      expect(trips.currentTripId, id, reason: 'the same drive continued');

      // Compared as a set rather than a count, so this asserts what it means
      // — no new trip appeared — regardless of what other tests left behind.
      final after = (await TripDao().getAll()).map((t) => t.id).toSet();
      expect(after, before);
    });

    test('the trip is marked as navigation, and keeps its metadata', () async {
      final id = await startNavigationTrip();

      for (var i = 1; i <= 6; i++) {
        await feed(fixAt(line[i], second: i * 2));
      }

      await trips.finishTrip(
        endPoint: fixAt(line[6], second: 20),
        navigation: navigation.outcome.toMetadata(),
      );

      final trip = await TripDao().getById(id);

      expect(trip!.type, TripType.navigation);
      expect(trip.isNavigation, isTrue);
      expect(trip.destinationName, 'DTU');
      expect(trip.destination!.latitude, closeTo(line.last.latitude, 0.0001));
      expect(trip.plannedDistance, closeTo(2000, 20));
      expect(trip.plannedDuration, closeTo(600, 1));
      expect(trip.rerouteCount, 0);

      // Planned and actual are kept apart. The actual figures came from GPS
      // and know nothing about any plan.
      expect(trip.totalDistance, isNot(closeTo(2000, 1)));
    });

    test('a tracked trip carries no navigation metadata at all', () async {
      await trips.startTrip(
        name: 'Ordinary',
        startPoint: fixAt(line.first),
        vehicleId: vehicleId,
      );
      final id = trips.currentTripId!;

      await trips.recordPoint(fixAt(line[3], second: 6));
      await trips.finishTrip(endPoint: fixAt(line[4], second: 10));

      final trip = await TripDao().getById(id);

      expect(trip!.type, TripType.tracking);
      expect(trip.destination, isNull);
      expect(trip.plannedDistance, isNull);
      expect(trip.rerouteCount, isNull);
      expect(trip.hasPlannedRoute, isFalse);
    });

    test('discarding goes through the ordinary lifecycle', () async {
      final id = await startNavigationTrip();
      for (var i = 1; i <= 5; i++) {
        await feed(fixAt(line[i], second: i * 2));
      }

      expect(await TripDao().getById(id), isNotNull);

      await trips.discardCurrentTrip();

      // Row, route and stops all gone, through the same deletion every other
      // removal uses.
      expect(await TripDao().getById(id), isNull);
      expect(await LocationPointDao().getByTripId(id), isEmpty);
      expect(await StopDao().forTrip(id), isEmpty);
      expect(trips.isRecording, isFalse);
    });

    test('discarding when nothing is recording is harmless', () async {
      await trips.discardCurrentTrip();
      expect(trips.isRecording, isFalse);
    });
  });
}
