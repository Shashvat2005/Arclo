import 'package:car_tracker/core/navigation/arrival_detector.dart';
import 'package:car_tracker/core/navigation/geocoding_provider.dart';
import 'package:car_tracker/core/navigation/navigation_state.dart';
import 'package:car_tracker/core/navigation/off_route_detector.dart';
import 'package:car_tracker/core/navigation/route_models.dart';
import 'package:car_tracker/core/navigation/route_preferences.dart';
import 'package:car_tracker/core/navigation/routing_capabilities.dart';
import 'package:car_tracker/core/navigation/routing_provider.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/services/navigation/navigation_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'support/route_fixtures.dart';

/// A routing backend under the test's control.
class FakeRoutingProvider implements RoutingProvider {
  FakeRoutingProvider({required this.route, this.alternatives = const []});

  RouteAlternative route;
  List<RouteAlternative> alternatives;

  /// Set to make the next call fail.
  RoutingFailure? failure;

  int calls = 0;
  int cancels = 0;
  final List<RouteRequest> requests = [];

  @override
  RoutingCapabilities capabilities = const RoutingCapabilities(
    priorities: {RoutePriority.fastest, RoutePriority.shortest},
    avoidances: {RoadAvoidance.tolls},
    supportsAlternatives: true,
  );

  @override
  String get name => 'Fake';

  @override
  bool get isConfigured => true;

  @override
  Future<RouteResult> calculateRoute(RouteRequest request) async {
    calls++;
    requests.add(request);

    final problem = failure;
    if (problem != null) throw problem;

    return RouteResult(request: request, routes: [route]);
  }

  @override
  Future<RouteResult> calculateAlternatives(
    RouteRequest request, {
    int limit = 3,
  }) async {
    calls++;
    requests.add(request);

    final problem = failure;
    if (problem != null) throw problem;

    return RouteResult(request: request, routes: [route, ...alternatives]);
  }

  @override
  void cancel() => cancels++;

  @override
  void dispose() {}
}

late List<LatLng> line;
late RouteAlternative straightRoute;
late FakeRoutingProvider routing;
late NavigationController controller;

const _distance = Distance();

GeoPlace destinationAt(LatLng point, {String title = 'India Gate'}) =>
    GeoPlace(title: title, coordinate: point, kind: PlaceKind.landmark);

LocationPoint fixAt(LatLng point, {double speed = 15, double accuracy = 5}) {
  return LocationPoint(
    latitude: point.latitude,
    longitude: point.longitude,
    altitude: 0,
    speed: speed,
    bearing: 90,
    accuracy: accuracy,
    timestamp: DateTime(2026, 1, 1),
  );
}

/// Drives from the start of the route to [index], one fix per point.
void driveTo(int index, {double speed = 15}) {
  for (var i = 0; i <= index; i++) {
    controller.onLocation(fixAt(line[i], speed: speed));
  }
}

void main() {
  setUp(() {
    line = straightLine(count: 21, spacing: 100);
    straightRoute = routeFrom(line, stepCount: 2, duration: 600);
    routing = FakeRoutingProvider(route: straightRoute);

    controller = NavigationController(
      routingProvider: () => routing,
      now: () => DateTime(2026, 1, 1, 19, 0),
    );
  });

  tearDown(() => controller.dispose());

  group('the state machine', () {
    test('starts idle, with nothing to draw', () {
      expect(controller.phase, NavigationPhase.idle);
      expect(controller.session.showsRoute, isFalse);
      expect(controller.session.hasDestination, isFalse);
    });

    test('searching and cancelling returns where it came from', () {
      controller.beginSearch();
      expect(controller.phase, NavigationPhase.searching);

      controller.cancelSearch();
      expect(controller.phase, NavigationPhase.idle);
    });

    test('choosing a destination calculates and previews', () async {
      await controller.setDestination(
        destinationAt(line.last),
        origin: line.first,
      );

      expect(controller.phase, NavigationPhase.routePreview);
      expect(controller.session.routes, hasLength(1));
      expect(controller.session.showsRoute, isTrue);
      expect(routing.calls, 1);
    });

    test('starting navigation begins following', () async {
      await controller.setDestination(
        destinationAt(line.last),
        origin: line.first,
      );
      controller.start();

      expect(controller.phase, NavigationPhase.navigating);
      expect(controller.session.isActive, isTrue);
      expect(controller.session.plannedDistance, closeTo(2000, 20));
      expect(controller.session.plannedDuration, closeTo(600, 1));
    });

    test('stopping ends guidance and leaves the recording alone', () async {
      await controller.setDestination(
        destinationAt(line.last),
        origin: line.first,
      );
      controller.start();
      controller.stop();

      expect(controller.phase, NavigationPhase.stopped);
      // Nothing in this class can end a trip; that is TripService's job and
      // the caller's decision.
      expect(routing.cancels, greaterThan(0));
    });

    test('resetting clears the destination entirely', () async {
      await controller.setDestination(
        destinationAt(line.last),
        origin: line.first,
      );
      controller.reset();

      expect(controller.phase, NavigationPhase.idle);
      expect(controller.session.hasDestination, isFalse);
      expect(controller.session.routes, isEmpty);
    });

    test('phases agree about what the screen should show', () {
      expect(NavigationPhase.navigating.isActive, isTrue);
      expect(NavigationPhase.rerouting.isActive, isTrue);
      expect(NavigationPhase.arrived.isActive, isTrue);
      expect(NavigationPhase.routePreview.isActive, isFalse);

      expect(NavigationPhase.routePreview.hasRoute, isTrue);
      expect(NavigationPhase.idle.hasRoute, isFalse);

      expect(NavigationPhase.navigating.canSearch, isFalse);
      expect(NavigationPhase.idle.canSearch, isTrue);
    });
  });

  group('choosing between routes', () {
    setUp(() {
      routing.alternatives = [
        routeFrom(
          line,
          stepCount: 2,
          duration: 700,
          id: 'r2',
          label: 'Shorter',
        ),
      ];
    });

    test('alternatives are offered, best first', () async {
      await controller.setDestination(
        destinationAt(line.last),
        origin: line.first,
      );

      expect(controller.session.routes, hasLength(2));
      expect(controller.session.route!.id, 'r1');
    });

    test('the user can pick a different one', () async {
      await controller.setDestination(
        destinationAt(line.last),
        origin: line.first,
      );
      controller.selectRoute(1);

      expect(controller.session.route!.id, 'r2');
    });

    test('and navigation follows the one they picked', () async {
      await controller.setDestination(
        destinationAt(line.last),
        origin: line.first,
      );
      controller.selectRoute(1);
      controller.start();

      expect(controller.session.plannedDuration, closeTo(700, 1));
    });

    test('an index that does not exist is ignored', () async {
      await controller.setDestination(
        destinationAt(line.last),
        origin: line.first,
      );

      controller.selectRoute(99);
      controller.selectRoute(-1);

      expect(controller.session.selectedRouteIndex, 0);
    });
  });

  group('following the route', () {
    setUp(() async {
      await controller.setDestination(
        destinationAt(line.last),
        origin: line.first,
      );
      controller.start();
    });

    test('progress advances with the vehicle', () {
      driveTo(5);

      final progress = controller.progress!;
      expect(progress.travelled, closeTo(500, 20));
      expect(progress.remainingDistance, closeTo(1500, 20));
      expect(progress.fraction, closeTo(0.25, 0.02));
    });

    test('the next maneuver and its distance are available', () {
      driveTo(3);

      final progress = controller.progress!;
      expect(progress.nextManeuver, isNotNull);
      expect(progress.distanceToManeuver, greaterThan(0));
    });

    test('driving does not recalculate the route', () {
      driveTo(15);

      // Once, when the destination was set. A route per fix would be fifteen
      // requests for one drive down a straight road.
      expect(routing.calls, 1);
    });

    test('an estimated arrival time falls out of the remaining duration', () {
      driveTo(10);

      final eta = controller.progress!.arrivalFrom(DateTime(2026, 1, 1, 19, 0));
      // Half the route left, of a ten-minute route.
      expect(
        eta.difference(DateTime(2026, 1, 1, 19, 0)).inSeconds,
        closeTo(300, 30),
      );
    });
  });

  group('leaving the route', () {
    setUp(() async {
      await controller.setDestination(
        destinationAt(line.last),
        origin: line.first,
      );
      controller.start();
      driveTo(4);
    });

    test('a single bad fix does not reroute', () async {
      controller.onLocation(fixAt(_distance.offset(line[5], 400, 0)));
      controller.onLocation(fixAt(line[6]));

      await Future<void>.delayed(Duration.zero);

      expect(controller.phase, NavigationPhase.navigating);
      expect(routing.calls, 1);
    });

    test('sustained deviation recalculates, once', () async {
      for (var i = 0; i < 8; i++) {
        controller.onLocation(fixAt(_distance.offset(line[5 + i], 400, 0)));
      }

      await Future<void>.delayed(Duration.zero);

      expect(routing.calls, 2, reason: 'one reroute, not one per fix');
      expect(controller.session.rerouteCount, 1);
      expect(controller.phase, NavigationPhase.navigating);
    });

    test('rerouting keeps the destination and the original plan', () async {
      final plannedBefore = controller.session.plannedDistance;

      for (var i = 0; i < 8; i++) {
        controller.onLocation(fixAt(_distance.offset(line[5 + i], 400, 0)));
      }
      await Future<void>.delayed(Duration.zero);

      expect(controller.session.destination!.title, 'India Gate');
      // What the driver was promised at the start. A reroute replaces the
      // live route; it must not rewrite history.
      expect(controller.session.plannedDistance, plannedBefore);
    });

    test('it reroutes from where the vehicle actually is', () async {
      for (var i = 0; i < 8; i++) {
        controller.onLocation(fixAt(_distance.offset(line[5 + i], 400, 0)));
      }
      await Future<void>.delayed(Duration.zero);

      final origin = routing.requests.last.origin;
      expect(origin.latitude, isNot(closeTo(line.first.latitude, 0.0001)));
    });

    test('a failed reroute keeps the old route and says so', () async {
      routing.failure = const RoutingFailure(RoutingProblem.serverUnavailable);

      for (var i = 0; i < 8; i++) {
        controller.onLocation(fixAt(_distance.offset(line[5 + i], 400, 0)));
      }
      await Future<void>.delayed(Duration.zero);

      // Still navigating, still on the old plan, still recording. The old
      // route is the best information available.
      expect(controller.phase, NavigationPhase.navigating);
      expect(controller.session.route, isNotNull);
      expect(
        controller.session.failure!.problem,
        RoutingProblem.serverUnavailable,
      );
      expect(controller.session.rerouteCount, 0);
    });
  });

  group('arriving', () {
    setUp(() async {
      await controller.setDestination(
        destinationAt(line.last),
        origin: line.first,
      );
      controller.start();
    });

    test('driving past the destination is not arriving', () {
      for (var i = 0; i < 6; i++) {
        controller.onLocation(fixAt(line.last, speed: 14));
      }

      expect(controller.phase, NavigationPhase.navigating);
    });

    test('stopping at it is', () {
      driveTo(19);
      for (var i = 0; i < 4; i++) {
        controller.onLocation(fixAt(line.last, speed: 0.2));
      }

      expect(controller.phase, NavigationPhase.arrived);
    });

    test('arrival needs consecutive stopped fixes with known speed', () {
      for (final speed in [0.0, 0.0, 12.0, 0.0, 0.0, -1.0, 0.0, 0.0]) {
        controller.onLocation(fixAt(line.last, speed: speed));
        expect(controller.phase, NavigationPhase.navigating);
      }
      controller.onLocation(fixAt(line.last, speed: 0));
      expect(controller.phase, NavigationPhase.arrived);
    });

    test('arrival does not stop the recording', () {
      driveTo(19);
      for (var i = 0; i < 6; i++) {
        controller.onLocation(fixAt(line.last, speed: 0));
      }

      // Guidance is done; the trip is not, until the user says so.
      expect(controller.phase, NavigationPhase.arrived);
      expect(controller.session.isActive, isTrue);
    });

    test('and it does not reroute at the door', () async {
      driveTo(19);
      for (var i = 0; i < 10; i++) {
        controller.onLocation(fixAt(line.last, speed: 0));
      }
      await Future<void>.delayed(Duration.zero);

      expect(routing.calls, 1);
    });
  });

  group('what the trip remembers', () {
    test('a plain navigation trip', () async {
      await controller.setDestination(
        destinationAt(line.last, title: 'DTU'),
        origin: line.first,
      );
      controller.start();
      driveTo(10);

      final outcome = controller.outcome;
      expect(outcome.destination!.title, 'DTU');
      expect(outcome.plannedDistance, closeTo(2000, 20));
      expect(outcome.plannedDuration, closeTo(600, 1));
      expect(outcome.rerouteCount, 0);
    });

    test('planned and final planned are kept apart', () async {
      routing.route = straightRoute;
      await controller.setDestination(
        destinationAt(line.last),
        origin: line.first,
      );
      controller.start();

      // A reroute onto a longer plan.
      routing.route = routeFrom(line, stepCount: 2, duration: 900, id: 'r9');
      for (var i = 0; i < 8; i++) {
        controller.onLocation(fixAt(_distance.offset(line[5 + i], 400, 0)));
      }
      await Future<void>.delayed(Duration.zero);

      final outcome = controller.outcome;
      expect(outcome.plannedDuration, closeTo(600, 1));
      expect(outcome.finalPlannedDuration, closeTo(900, 1));
      expect(outcome.rerouteCount, 1);
    });
  });

  group('when routing will not work', () {
    test(
      'a routing failure is reported and the destination survives',
      () async {
        routing.failure = const RoutingFailure(RoutingProblem.offline);

        await controller.setDestination(
          destinationAt(line.last),
          origin: line.first,
        );

        expect(controller.phase, NavigationPhase.failed);
        expect(controller.session.destination, isNotNull);
        expect(
          controller.session.failure!.message,
          contains('offline routing graph'),
        );
      },
    );

    test('and retrying works once the server comes back', () async {
      routing.failure = const RoutingFailure(RoutingProblem.timedOut);
      await controller.setDestination(
        destinationAt(line.last),
        origin: line.first,
      );
      expect(controller.phase, NavigationPhase.failed);

      routing.failure = null;
      await controller.calculateRoutes(origin: line.first);

      expect(controller.phase, NavigationPhase.routePreview);
      expect(controller.session.failure, isNull);
    });

    test('preferences the backend cannot honour are dropped', () async {
      controller.preferences = const RoutePreferences(
        priority: RoutePriority.economy,
        avoid: {RoadAvoidance.tolls, RoadAvoidance.ferries},
      );

      await controller.setDestination(
        destinationAt(line.last),
        origin: line.first,
      );

      final sent = routing.requests.single.preferences;
      expect(sent.priority, RoutePriority.fastest);
      expect(sent.avoid, {RoadAvoidance.tolls});
    });
  });

  group('the tuning that keeps it sane', () {
    test('invalid deviations and accuracy cannot trigger rerouting', () {
      final detector = OffRouteDetector(sustainedFixes: 2);
      expect(detector.update(deviation: double.nan, accuracy: 5), isFalse);
      expect(detector.update(deviation: 300, accuracy: double.nan), isFalse);
      expect(detector.update(deviation: 300, accuracy: -1), isFalse);
      expect(detector.consecutiveOffRoute, 0);
    });
    test('the thresholds are internal, not user settings', () {
      // Deliberately constants: a five-metre tolerance produces a reroute
      // every thirty seconds, and a user who set it would conclude the app
      // is broken rather than that they had misconfigured it.
      expect(OffRouteDetector.defaultTolerance, greaterThanOrEqualTo(30));
      expect(OffRouteDetector.defaultSustainedFixes, greaterThanOrEqualTo(3));
      expect(ArrivalDetector.defaultSustainedFixes, greaterThanOrEqualTo(2));
    });
  });
}
