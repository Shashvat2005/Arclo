import 'dart:async';

import 'package:car_tracker/core/navigation/arrival_detector.dart';
import 'package:car_tracker/core/navigation/geocoding_provider.dart';
import 'package:car_tracker/core/navigation/navigation_state.dart';
import 'package:car_tracker/core/navigation/off_route_detector.dart';
import 'package:car_tracker/core/navigation/route_models.dart';
import 'package:car_tracker/core/navigation/route_preferences.dart';
import 'package:car_tracker/core/navigation/route_progress_matcher.dart';
import 'package:car_tracker/core/navigation/routing_provider.dart';
import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/navigation_metadata.dart';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

/// Runs one navigation session.
///
/// **It does not own a location stream.** Fixes are pushed in through
/// [onLocation] by whoever is already receiving them, which is Home, which
/// gets them from TripService, which gets them from the one and only
/// LocationService. There is deliberately no `LocationService` reference in
/// this file: a navigation controller that opened its own stream would double
/// the GPS load, halve the battery life, and produce two slightly different
/// ideas of where the vehicle is.
///
/// It also does not record. Starting, finishing and discarding a trip belong
/// to TripService, and the caller does both in order — see [start], which
/// takes the fact that recording has begun rather than causing it.
class NavigationController extends ChangeNotifier {
  NavigationController({
    required RoutingProvider Function() routingProvider,
    OffRouteDetector? offRoute,
    ArrivalDetector? arrival,
    Distance? distance,
    DateTime Function()? now,
  }) : _routingProvider = routingProvider,
       _offRoute = offRoute ?? OffRouteDetector(),
       _arrival = arrival ?? ArrivalDetector(),
       _distance = distance ?? const Distance(),
       _now = now ?? DateTime.now;

  /// Resolved per call, so changing the routing service in Settings takes
  /// effect on the next route rather than on the next launch.
  final RoutingProvider Function() _routingProvider;

  final OffRouteDetector _offRoute;
  final ArrivalDetector _arrival;
  final Distance _distance;
  final DateTime Function() _now;

  NavigationSession _session = const NavigationSession();
  NavigationSession get session => _session;

  RouteProgressMatcher? _matcher;

  /// Guards against two calculations running at once, and lets a stale one be
  /// discarded when it lands.
  int _calculation = 0;

  /// Where the vehicle was last seen. Fed in, never fetched.
  LatLng? _location;
  double _speed = 0;

  TravelMode _travelMode = TravelMode.defaultMode;

  NavigationPhase get phase => _session.phase;
  RouteAlternative? get route => _session.route;
  RouteProgress? get progress => _session.progress;

  /// The travel mode routes are planned for.
  ///
  /// Set by Home from the user's current mode. Navigation does not own it.
  void setTravelMode(TravelMode mode) => _travelMode = mode;

  /// Opens the destination search.
  void beginSearch() {
    if (!_session.phase.canSearch) return;
    _update(_session.copyWith(phase: NavigationPhase.searching));
  }

  /// Closes it without choosing anything.
  void cancelSearch() {
    if (_session.phase != NavigationPhase.searching) return;

    _update(
      _session.copyWith(
        phase: _session.route != null
            ? NavigationPhase.routePreview
            : (_session.hasDestination
                  ? NavigationPhase.destinationSelected
                  : NavigationPhase.idle),
      ),
    );
  }

  /// Chooses where to go, and starts planning.
  ///
  /// [origin] is where to route from — the vehicle's position, which the
  /// caller has and this class does not go looking for.
  Future<void> setDestination(GeoPlace destination, {LatLng? origin}) async {
    _routingProvider().cancel();

    _update(
      NavigationSession(
        phase: NavigationPhase.destinationSelected,
        destination: destination,
      ),
    );

    await calculateRoutes(origin: origin);
  }

  /// Plans routes to the current destination.
  ///
  /// Called when the destination changes, when the user retries, and on a
  /// sustained deviation — never on an ordinary location update. A route
  /// recalculated on every fix would be a request per second and a line that
  /// twitches.
  Future<void> calculateRoutes({LatLng? origin}) async {
    final destination = _session.destination;
    if (destination == null) return;

    final from = origin ?? _location;
    if (from == null) {
      _fail(const RoutingFailure(RoutingProblem.noRouteFound, 'no origin'));
      return;
    }

    final provider = _routingProvider();

    if (!provider.capabilities.supportsTravelMode(_travelMode)) {
      // Named rather than silently routed as something else: a train journey
      // planned along roads is a confident, detailed, entirely wrong answer.
      _fail(
        RoutingFailure(RoutingProblem.travelModeUnsupported, _travelMode.label),
      );
      return;
    }

    final generation = ++_calculation;

    _update(
      _session.copyWith(phase: NavigationPhase.calculating, clearFailure: true),
    );

    try {
      final result = await provider.calculateAlternatives(
        RouteRequest(
          origin: from,
          destination: destination.coordinate,
          travelMode: _travelMode,
          preferences: provider.capabilities.clamp(_preferences),
          alternatives: provider.capabilities.supportsAlternatives,
          destinationName: destination.title,
        ),
      );

      // The user changed their mind while this was in flight.
      if (generation != _calculation) return;

      _adoptRoutes(result.routes, preview: true);
    } on RoutingFailure catch (failure) {
      if (generation != _calculation) return;
      _fail(failure);
    } catch (e) {
      if (generation != _calculation) return;
      _fail(RoutingFailure(RoutingProblem.malformedResponse, '$e'));
    }
  }

  /// The preferences to route with. Replaced by the caller in production.
  RoutePreferences _preferences = const RoutePreferences();

  set preferences(RoutePreferences value) => _preferences = value;

  /// Picks one of the previewed routes.
  void selectRoute(int index) {
    if (index < 0 || index >= _session.routes.length) return;
    if (index == _session.selectedRouteIndex) return;

    _matcher = RouteProgressMatcher(route: _session.routes[index]);
    _update(_session.copyWith(selectedRouteIndex: index, clearProgress: true));
  }

  /// Begins following the selected route.
  ///
  /// The caller starts the recording first and calls this second. Nothing
  /// here touches TripService: the trip lifecycle has one owner, and adding
  /// a second would be two things that both think they can end a drive.
  void start() {
    final route = _session.route;
    if (route == null) return;

    _offRoute.reset();
    _arrival.reset();
    _matcher = RouteProgressMatcher(route: route);

    _update(
      _session.copyWith(
        phase: NavigationPhase.navigating,
        plannedDistance: route.distance,
        plannedDuration: route.duration,
        startedAt: _now(),
        rerouteCount: 0,
        clearFailure: true,
      ),
    );
  }

  /// Feeds one fix.
  ///
  /// The same [LocationPoint] the recorder just saw. Cheap on purpose: it
  /// walks a short window of the route polyline and updates two counters.
  /// Anything expensive here would run once a second for the whole drive.
  void onLocation(LocationPoint point) {
    _location = LatLng(point.latitude, point.longitude);
    _speed = point.speed;

    if (!_session.phase.isActive) return;

    final matcher = _matcher;
    if (matcher == null) return;

    final progress = matcher.locate(_location!);
    if (progress == null) return;

    _update(_session.copyWith(progress: progress), notify: true);

    if (_session.phase == NavigationPhase.arrived) return;

    // Arrival first: a vehicle stopped at the destination is often nominally
    // "off route" because the destination is set back from the road.
    final destination = _session.destination;
    if (destination != null) {
      final toDestination = _distance(_location!, destination.coordinate);

      if (_arrival.update(
        distanceToDestination: toDestination,
        speed: _speed,
      )) {
        _update(_session.copyWith(phase: NavigationPhase.arrived));
        return;
      }
    }

    if (_session.phase != NavigationPhase.navigating) return;

    if (_offRoute.update(
      deviation: progress.deviation,
      accuracy: point.accuracy,
    )) {
      unawaited(_reroute());
    }
  }

  /// Replaces the planned route, keeping the trip and the destination.
  ///
  /// Emphatically not a new trip: the drive continued, the statistics
  /// continued, and only the plan changed.
  Future<void> _reroute() async {
    final destination = _session.destination;
    final from = _location;
    if (destination == null || from == null) return;

    final provider = _routingProvider();
    final generation = ++_calculation;

    _update(_session.copyWith(phase: NavigationPhase.rerouting));

    try {
      final result = await provider.calculateRoute(
        RouteRequest(
          origin: from,
          destination: destination.coordinate,
          travelMode: _travelMode,
          preferences: provider.capabilities.clamp(_preferences),
          destinationName: destination.title,
        ),
      );

      if (generation != _calculation) return;

      _offRoute.reset();
      _adoptRoutes(result.routes, preview: false);

      _update(
        _session.copyWith(
          phase: NavigationPhase.navigating,
          rerouteCount: _session.rerouteCount + 1,
          clearFailure: true,
        ),
      );
    } catch (failure) {
      if (generation != _calculation) return;

      // The old route is still the best information available, and the drive
      // is still being recorded. Going back to it beats showing nothing.
      _offRoute.reset();
      _update(
        _session.copyWith(
          phase: NavigationPhase.navigating,
          failure: failure is RoutingFailure
              ? failure
              : const RoutingFailure(RoutingProblem.serverUnavailable),
        ),
      );
    }
  }

  /// Ends guidance. The caller decides what happens to the recording.
  void stop() {
    _routingProvider().cancel();
    _calculation++;
    _matcher = null;
    _offRoute.reset();
    _arrival.reset();

    _update(_session.copyWith(phase: NavigationPhase.stopped));
  }

  /// Clears everything, back to an empty Navigation screen.
  void reset() {
    _routingProvider().cancel();
    _calculation++;
    _matcher = null;
    _offRoute.reset();
    _arrival.reset();

    _update(const NavigationSession());
  }

  /// What to persist against the trip when it is saved.
  ///
  /// Deliberately small: coordinates, names and four numbers. Never the
  /// routing response, and never the geometry — the recorded GPS track is
  /// already the record of where the vehicle went, and storing the plan
  /// alongside it would double the rows to say something different.
  NavigationOutcome get outcome => NavigationOutcome(
    destination: _session.destination,
    plannedDistance: _session.plannedDistance,
    plannedDuration: _session.plannedDuration,
    finalPlannedDistance: _session.route?.distance,
    finalPlannedDuration: _session.route?.duration,
    rerouteCount: _session.rerouteCount,
  );

  void _adoptRoutes(List<RouteAlternative> routes, {required bool preview}) {
    _matcher = routes.isEmpty
        ? null
        : RouteProgressMatcher(route: routes.first);

    _update(
      _session.copyWith(
        phase: preview ? NavigationPhase.routePreview : _session.phase,
        routes: routes,
        selectedRouteIndex: 0,
        clearProgress: true,
        clearFailure: true,
      ),
    );
  }

  void _fail(RoutingFailure failure) {
    _update(_session.copyWith(phase: NavigationPhase.failed, failure: failure));
  }

  void _update(NavigationSession session, {bool notify = true}) {
    _session = session;
    if (notify) notifyListeners();
  }

  @override
  void dispose() {
    _routingProvider().cancel();
    super.dispose();
  }
}

/// What a finished navigation session is worth remembering.
@immutable
class NavigationOutcome {
  const NavigationOutcome({
    this.destination,
    this.plannedDistance,
    this.plannedDuration,
    this.finalPlannedDistance,
    this.finalPlannedDuration,
    this.rerouteCount = 0,
  });

  final GeoPlace? destination;

  /// What the first route promised.
  final double? plannedDistance;
  final double? plannedDuration;

  /// What the last route promised, after any rerouting.
  final double? finalPlannedDistance;
  final double? finalPlannedDuration;

  final int rerouteCount;

  /// The plain value the recorder stores.
  ///
  /// The conversion happens here rather than in TripService, so the recorder
  /// never sees a navigation type at all.
  NavigationMetadata toMetadata() => NavigationMetadata(
    destination: destination?.coordinate,
    destinationName: destination?.title,
    plannedDistance: plannedDistance,
    plannedDuration: plannedDuration,
    finalPlannedDistance: finalPlannedDistance,
    finalPlannedDuration: finalPlannedDuration,
    rerouteCount: rerouteCount,
  );
}
