import 'package:car_tracker/core/navigation/route_models.dart';
import 'package:car_tracker/core/navigation/routing_capabilities.dart';

/// Why a route could not be produced.
enum RoutingProblem {
  notConfigured,
  offline,
  timedOut,
  serverUnavailable,
  rateLimited,
  malformedResponse,
  noRouteFound,
  destinationUnreachable,
  travelModeUnsupported,
  cancelled;

  String get message => switch (this) {
    RoutingProblem.notConfigured =>
      'No routing service is configured. Set one up in Settings › Navigation.',
    RoutingProblem.offline =>
      'Routing needs a connection. An offline map does not include an offline '
          'routing graph.',
    RoutingProblem.timedOut => 'The routing service took too long to answer.',
    RoutingProblem.serverUnavailable =>
      'The routing service could not be reached.',
    RoutingProblem.rateLimited =>
      'The routing service is rate limiting this app. Try again shortly, or '
          'use your own server.',
    RoutingProblem.malformedResponse =>
      'The routing service sent an answer this app could not read.',
    RoutingProblem.noRouteFound => 'No route could be found to that place.',
    RoutingProblem.destinationUnreachable =>
      'That destination cannot be reached by this means of travel.',
    RoutingProblem.travelModeUnsupported =>
      'This routing provider cannot plan journeys for that travel mode.',
    RoutingProblem.cancelled => 'Route calculation was cancelled.',
  };

  /// Whether trying again might work. A rate limit or a timeout might; a
  /// destination in the sea will not.
  bool get isRetryable => switch (this) {
    RoutingProblem.timedOut ||
    RoutingProblem.serverUnavailable ||
    RoutingProblem.rateLimited ||
    RoutingProblem.offline => true,
    _ => false,
  };
}

/// Raised when routing fails.
///
/// Carries a [RoutingProblem] rather than a message so the UI says the same
/// thing everywhere, and so "no route exists" and "the server is down" stay
/// distinguishable — one is worth a retry button and the other is not.
class RoutingFailure implements Exception {
  const RoutingFailure(this.problem, [this.detail]);

  final RoutingProblem problem;

  /// Never a URL and never a key: this string reaches logs.
  final String? detail;

  String get message => problem.message;

  @override
  String toString() =>
      'RoutingFailure(${problem.name}${detail == null ? '' : ': $detail'})';
}

/// Plans routes.
///
/// Deliberately unrelated to [MapProviderKind]: the map is what you look at
/// and routing is what you follow, and the app must be able to draw MapTiler
/// while routing through Valhalla, or draw an offline archive while routing
/// through a service. Nothing in this file mentions tiles.
///
/// A provider owns exactly one concern — turning a [RouteRequest] into a
/// [RouteResult] — and knows nothing about GPS, trips or recording.
abstract class RoutingProvider {
  /// What this backend can do, for the settings UI.
  RoutingCapabilities get capabilities;

  /// What to call it.
  String get name;

  /// Whether it has everything it needs to answer.
  bool get isConfigured;

  /// Plans a single route.
  ///
  /// Throws [RoutingFailure]; never returns an empty result.
  Future<RouteResult> calculateRoute(RouteRequest request);

  /// Plans a route and up to [limit] alternatives.
  ///
  /// The default asks for one, which is correct for a backend that offers no
  /// alternatives: the result is still valid, it simply has one route in it.
  Future<RouteResult> calculateAlternatives(
    RouteRequest request, {
    int limit = 3,
  }) => calculateRoute(request);

  /// Abandons any request in flight.
  ///
  /// Called when the user changes destination mid-calculation, and when
  /// navigation stops. A cancelled request must never deliver its result
  /// afterwards.
  void cancel();

  /// Releases connections.
  void dispose() {}
}
