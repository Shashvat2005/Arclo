import 'package:car_tracker/core/navigation/route_preferences.dart';
import 'package:car_tracker/core/travel/travel_mode.dart';

/// What a routing backend can actually do.
///
/// Declared by each provider rather than assumed by the UI, so a preference
/// no backend honours is never offered. Showing "Avoid tolls" against an
/// engine that ignores it would be a switch that changes nothing — the user
/// would flip it, get the same route, and conclude the app is broken.
class RoutingCapabilities {
  const RoutingCapabilities({
    required this.travelModes,
    required this.priorities,
    required this.avoidances,
    this.supportsAlternatives = false,
    this.providesSpeedLimits = false,
    this.providesRoadNames = true,
    this.worksOffline = false,
  });

  /// No capabilities at all, for a provider that is not configured.
  static const RoutingCapabilities none = RoutingCapabilities(
    travelModes: {},
    priorities: {},
    avoidances: {},
  );

  /// The ways of travelling this backend can route for.
  ///
  /// A mode that is absent is refused with an explanation rather than
  /// silently routed as something else — routing a train journey along roads
  /// produces a confident, detailed, entirely wrong answer.
  final Set<TravelMode> travelModes;

  final Set<RoutePriority> priorities;
  final Set<RoadAvoidance> avoidances;

  final bool supportsAlternatives;

  /// Whether the response carries speed limits. Most public deployments do
  /// not, and inventing one would be worse than showing none.
  final bool providesSpeedLimits;

  final bool providesRoadNames;

  /// Whether routing works with no network.
  ///
  /// False for every provider today. An offline *basemap* is not an offline
  /// routing graph, and this flag is what keeps the app from implying it is.
  final bool worksOffline;

  bool supportsTravelMode(TravelMode mode) => travelModes.contains(mode);
  bool supportsPriority(RoutePriority priority) =>
      priorities.contains(priority);
  bool supportsAvoidance(RoadAvoidance avoidance) =>
      avoidances.contains(avoidance);

  bool get supportsTransit => travelModes.contains(TravelMode.train);
  bool get supportsAvoidTolls => avoidances.contains(RoadAvoidance.tolls);
  bool get supportsAvoidHighways => avoidances.contains(RoadAvoidance.highways);
  bool get supportsAvoidFerries => avoidances.contains(RoadAvoidance.ferries);
  bool get supportsShortest => priorities.contains(RoutePriority.shortest);
  bool get supportsFastest => priorities.contains(RoutePriority.fastest);

  /// Drops anything this backend cannot honour.
  ///
  /// So a preference set carried over from another provider degrades to
  /// something the current one will actually apply, rather than being sent
  /// and ignored.
  RoutePreferences clamp(RoutePreferences preferences) {
    return RoutePreferences(
      priority: supportsPriority(preferences.priority)
          ? preferences.priority
          : (priorities.contains(RoutePriority.fastest)
                ? RoutePriority.fastest
                : (priorities.firstOrNull ?? RoutePriority.fastest)),
      avoid: preferences.avoid.where(supportsAvoidance).toSet(),
    );
  }
}
