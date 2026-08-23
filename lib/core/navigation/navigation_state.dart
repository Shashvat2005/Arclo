import 'package:car_tracker/core/navigation/geocoding_provider.dart';
import 'package:car_tracker/core/navigation/route_models.dart';
import 'package:car_tracker/core/navigation/route_progress_matcher.dart';
import 'package:car_tracker/core/navigation/routing_provider.dart';

/// Where a navigation session is.
///
/// One value, not a drawer of booleans. `_searching && !_calculating &&
/// _hasRoute` is a state machine written badly — every combination is
/// reachable, most of them are nonsense, and nothing says which.
enum NavigationPhase {
  /// Navigation mode is open with no destination.
  idle,

  /// The search overlay is up.
  searching,

  /// A destination is chosen and nothing has been routed yet.
  destinationSelected,

  /// Waiting on the routing backend for the first route.
  calculating,

  /// Routes are on screen and the user is choosing.
  routePreview,

  /// Following a route, recording.
  navigating,

  /// Off route, waiting on a replacement. Still recording, still following
  /// the old route until the new one lands.
  rerouting,

  /// At the destination. Still recording until the user says otherwise.
  arrived,

  /// Navigation ended; the trip may or may not have been saved.
  stopped,

  /// Something went wrong and the user has to decide what to do.
  failed;

  /// Whether a route is being followed, which is what the map and the card
  /// key off.
  bool get isActive =>
      this == NavigationPhase.navigating ||
      this == NavigationPhase.rerouting ||
      this == NavigationPhase.arrived;

  /// Whether there is a route to draw.
  bool get hasRoute =>
      isActive ||
      this == NavigationPhase.routePreview ||
      this == NavigationPhase.calculating;

  /// Whether the destination search should be reachable.
  bool get canSearch =>
      this == NavigationPhase.idle ||
      this == NavigationPhase.searching ||
      this == NavigationPhase.destinationSelected ||
      this == NavigationPhase.routePreview ||
      this == NavigationPhase.stopped ||
      this == NavigationPhase.failed;

  String get label => switch (this) {
    NavigationPhase.idle => 'Ready',
    NavigationPhase.searching => 'Searching',
    NavigationPhase.destinationSelected => 'Destination set',
    NavigationPhase.calculating => 'Finding a route',
    NavigationPhase.routePreview => 'Choose a route',
    NavigationPhase.navigating => 'Navigating',
    NavigationPhase.rerouting => 'Recalculating route…',
    NavigationPhase.arrived => 'Arrived',
    NavigationPhase.stopped => 'Navigation ended',
    NavigationPhase.failed => 'Routing unavailable',
  };
}

/// Everything a navigation session is, at one moment.
///
/// Immutable, and replaced wholesale on every change. A widget rebuilding
/// from this cannot see half of an update — the destination changing and the
/// route still being the old one is a real bug in a mutable version of this,
/// and it draws a line to the wrong place for one frame.
class NavigationSession {
  const NavigationSession({
    this.phase = NavigationPhase.idle,
    this.destination,
    this.routes = const [],
    this.selectedRouteIndex = 0,
    this.progress,
    this.rerouteCount = 0,
    this.failure,
    this.plannedDistance,
    this.plannedDuration,
    this.startedAt,
  });

  final NavigationPhase phase;

  /// Where the user asked to go.
  final GeoPlace? destination;

  /// The routes on offer. Best first.
  final List<RouteAlternative> routes;

  final int selectedRouteIndex;

  /// Where the vehicle is along [route]. Null before the first fix.
  final RouteProgress? progress;

  /// How many times the route has been replaced since navigation started.
  final int rerouteCount;

  /// Why the session failed, when it has.
  final RoutingFailure? failure;

  /// The first route's distance and duration, kept even after rerouting.
  ///
  /// The planned figures are what the driver was promised at the start, and
  /// comparing them to what actually happened is the whole point of recording
  /// them. A reroute replaces the live route; it must not rewrite history.
  final double? plannedDistance;
  final double? plannedDuration;

  final DateTime? startedAt;

  /// The route being followed or previewed.
  RouteAlternative? get route => routes.isEmpty
      ? null
      : routes[selectedRouteIndex.clamp(0, routes.length - 1)];

  bool get hasDestination => destination != null;

  bool get isActive => phase.isActive;

  /// Whether the map should draw a planned route line.
  bool get showsRoute => phase.hasRoute && route != null;

  NavigationSession copyWith({
    NavigationPhase? phase,
    GeoPlace? destination,
    List<RouteAlternative>? routes,
    int? selectedRouteIndex,
    RouteProgress? progress,
    int? rerouteCount,
    RoutingFailure? failure,
    double? plannedDistance,
    double? plannedDuration,
    DateTime? startedAt,
    bool clearDestination = false,
    bool clearFailure = false,
    bool clearProgress = false,
  }) {
    return NavigationSession(
      phase: phase ?? this.phase,
      destination: clearDestination ? null : (destination ?? this.destination),
      routes: routes ?? this.routes,
      selectedRouteIndex: selectedRouteIndex ?? this.selectedRouteIndex,
      progress: clearProgress ? null : (progress ?? this.progress),
      rerouteCount: rerouteCount ?? this.rerouteCount,
      failure: clearFailure ? null : (failure ?? this.failure),
      plannedDistance: plannedDistance ?? this.plannedDistance,
      plannedDuration: plannedDuration ?? this.plannedDuration,
      startedAt: startedAt ?? this.startedAt,
    );
  }

  @override
  String toString() =>
      'NavigationSession(${phase.name}, routes: ${routes.length}, '
      'reroutes: $rerouteCount)';
}
