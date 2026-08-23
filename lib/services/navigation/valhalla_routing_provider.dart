import 'dart:async';
import 'dart:convert';

import 'package:car_tracker/core/navigation/polyline_codec.dart';
import 'package:car_tracker/core/navigation/route_models.dart';
import 'package:car_tracker/core/navigation/route_preferences.dart';
import 'package:car_tracker/core/navigation/routing_capabilities.dart';
import 'package:car_tracker/core/navigation/routing_provider.dart';
import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

/// Routes through a Valhalla server.
///
/// The only file in the app that knows what Valhalla's JSON looks like.
/// Everything above it deals in [RouteResult], which is why a second routing
/// backend is a new class here and no change anywhere else.
///
/// Says nothing about map tiles, and reads nothing from the map settings. A
/// user drawing an offline PMTiles archive and routing through a server is an
/// ordinary combination, not a special case.
class ValhallaRoutingProvider implements RoutingProvider {
  ValhallaRoutingProvider({
    required this.endpoint,
    this.apiKey = '',
    http.Client? client,
    this.timeout = const Duration(seconds: 20),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  /// The server's base URL, e.g. `https://valhalla.example.com`.
  ///
  /// Configured rather than compiled in. Public Valhalla deployments exist
  /// and are useful for development, but every one of them is a fair-use
  /// service that can rate limit or disappear — see
  /// [RoutingSettingsService.publicDemoEndpoint], which is offered as a
  /// clearly-labelled suggestion and never as a default.
  final String endpoint;

  /// Only some deployments need one. Appended as a query parameter and never
  /// written to a log or an error message.
  final String apiKey;

  final Duration timeout;

  final http.Client _client;
  final bool _ownsClient;

  /// Bumped on every cancel, so a response that arrives after the user moved
  /// on is dropped rather than drawn.
  int _generation = 0;

  @override
  String get name => 'Valhalla';

  @override
  bool get isConfigured => endpoint.trim().isNotEmpty;

  /// What a stock Valhalla deployment actually does.
  ///
  /// Notably absent, and absent on purpose:
  ///
  ///  * **Train.** `multimodal` costing exists but only answers where the
  ///    server was built with GTFS transit feeds, which no general
  ///    deployment is. Routing a train journey along roads would produce a
  ///    detailed, confident, completely wrong answer, so the mode is refused
  ///    instead — see [RoutingProblem.travelModeUnsupported].
  ///  * **Balanced.** Valhalla has fastest and shortest and nothing between
  ///    them. A third option that sent identical parameters would be a
  ///    control that does nothing.
  ///  * **Avoid unpaved.** There is no costing option that means this. The
  ///    nearest, `use_tracks`, covers a narrower category, and mapping the
  ///    two would quietly under-deliver.
  ///  * **Speed limits.** Returned only where the server was built from data
  ///    carrying them and configured to expose them, so the capability is
  ///    declared false and the badge stays hidden unless a step actually
  ///    arrives with one.
  @override
  RoutingCapabilities get capabilities => const RoutingCapabilities(
    travelModes: {TravelMode.walking, TravelMode.cycling, TravelMode.car},
    priorities: {
      RoutePriority.fastest,
      RoutePriority.shortest,
      RoutePriority.economy,
    },
    avoidances: {
      RoadAvoidance.tolls,
      RoadAvoidance.highways,
      RoadAvoidance.ferries,
    },
    supportsAlternatives: true,
    providesSpeedLimits: false,
    providesRoadNames: true,
    worksOffline: false,
  );

  @override
  Future<RouteResult> calculateRoute(RouteRequest request) =>
      _request(request, alternates: 0);

  @override
  Future<RouteResult> calculateAlternatives(
    RouteRequest request, {
    int limit = 3,
  }) => _request(request, alternates: (limit - 1).clamp(0, 2));

  @override
  void cancel() => _generation++;

  @override
  void dispose() {
    cancel();
    if (_ownsClient) _client.close();
  }

  Future<RouteResult> _request(
    RouteRequest request, {
    required int alternates,
  }) async {
    if (!isConfigured) {
      throw const RoutingFailure(RoutingProblem.notConfigured);
    }

    final costing = _costingFor(request.travelMode);
    if (costing == null) {
      throw RoutingFailure(
        RoutingProblem.travelModeUnsupported,
        request.travelMode.label,
      );
    }

    final generation = _generation;
    final body = _body(request, costing: costing, alternates: alternates);

    final http.Response response;
    try {
      response = await _client
          .post(
            _url(),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const RoutingFailure(RoutingProblem.timedOut);
    } catch (e) {
      // No connection, DNS failure, TLS failure, a server that hung up. From
      // here they are one event, and the detail deliberately omits the URL,
      // which carries the key.
      throw RoutingFailure(
        RoutingProblem.serverUnavailable,
        e.runtimeType.toString(),
      );
    }

    // The user changed destination, or navigation stopped, while this was in
    // flight. Delivering it now would draw a route to somewhere they left.
    if (generation != _generation) {
      throw const RoutingFailure(RoutingProblem.cancelled);
    }

    if (response.statusCode == 429) {
      throw const RoutingFailure(RoutingProblem.rateLimited);
    }
    if (response.statusCode >= 500) {
      throw RoutingFailure(
        RoutingProblem.serverUnavailable,
        'HTTP ${response.statusCode}',
      );
    }
    if (response.statusCode != 200) {
      // Valhalla answers 400 for "no route" as well as for a bad request, and
      // distinguishes them with its own error code.
      throw _failureFromBody(response.body, response.statusCode);
    }

    return parseResponse(response.body, request);
  }

  Uri _url() {
    final base = endpoint.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/route');

    if (apiKey.trim().isEmpty) return uri;
    return uri.replace(
      queryParameters: {...uri.queryParameters, 'api_key': apiKey.trim()},
    );
  }

  /// Turns a response body into routes.
  ///
  /// Public and separate from the request so parsing can be tested against
  /// captured Valhalla responses without a server.
  @visibleForTesting
  RouteResult parseResponse(String body, RouteRequest request) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw const RoutingFailure(RoutingProblem.malformedResponse, 'not JSON');
    }

    if (decoded is! Map<String, Object?>) {
      throw const RoutingFailure(RoutingProblem.malformedResponse);
    }

    final routes = <RouteAlternative>[];

    final primary = _alternativeFrom(decoded['trip'], 'route-0');
    if (primary != null) routes.add(primary);

    final alternates = decoded['alternates'];
    if (alternates is List) {
      for (var i = 0; i < alternates.length; i++) {
        final entry = alternates[i];
        final trip = entry is Map<String, Object?> ? entry['trip'] : entry;
        final alternative = _alternativeFrom(trip, 'route-${i + 1}');
        if (alternative != null) routes.add(alternative);
      }
    }

    if (routes.isEmpty) {
      throw const RoutingFailure(RoutingProblem.noRouteFound);
    }

    return RouteResult(request: request, routes: _labelled(routes));
  }

  /// Names the alternatives by how they differ, which is the only thing that
  /// makes a list of three near-identical times legible.
  List<RouteAlternative> _labelled(List<RouteAlternative> routes) {
    if (routes.length < 2) {
      return [
        RouteAlternative(
          id: routes.first.id,
          summary: routes.first.summary,
          geometry: routes.first.geometry,
          steps: routes.first.steps,
          label: 'Fastest',
          warnings: routes.first.warnings,
        ),
      ];
    }

    final quickest = routes
        .reduce((a, b) => a.duration <= b.duration ? a : b)
        .id;
    final shortest = routes
        .reduce((a, b) => a.distance <= b.distance ? a : b)
        .id;

    return [
      for (final route in routes)
        RouteAlternative(
          id: route.id,
          summary: route.summary,
          geometry: route.geometry,
          steps: route.steps,
          label: route.id == quickest
              ? 'Fastest'
              : (route.id == shortest ? 'Shorter' : 'Alternative'),
          warnings: route.warnings,
        ),
    ];
  }

  RouteAlternative? _alternativeFrom(Object? trip, String id) {
    if (trip is! Map<String, Object?>) return null;

    final legs = trip['legs'];
    if (legs is! List || legs.isEmpty) return null;

    final geometry = <LatLng>[];
    final steps = <RouteStep>[];

    for (final leg in legs) {
      if (leg is! Map<String, Object?>) continue;

      final shape = leg['shape'];
      final legPoints = shape is String
          ? PolylineCodec.decode(
              shape,
              precision: PolylineCodec.valhallaPrecision,
            )
          : const <LatLng>[];

      // Legs share their boundary point; keeping both would put a zero-length
      // segment in the middle of the route.
      final offset = geometry.isEmpty ? 0 : 1;
      geometry.addAll(legPoints.skip(offset));

      final maneuvers = leg['maneuvers'];
      if (maneuvers is! List) continue;

      for (final raw in maneuvers) {
        final step = _stepFrom(raw, legPoints);
        if (step != null) steps.add(step);
      }
    }

    if (geometry.length < 2) return null;

    final summary = trip['summary'];
    final distance = summary is Map<String, Object?>
        ? _kmToMetres(summary['length'])
        : null;
    final duration = summary is Map<String, Object?>
        ? _asDouble(summary['time'])
        : null;

    return RouteAlternative(
      id: id,
      summary: RouteSummary(
        distance: distance ?? _lengthOf(steps),
        duration: duration ?? _durationOf(steps),
      ),
      geometry: geometry,
      steps: steps,
    );
  }

  RouteStep? _stepFrom(Object? raw, List<LatLng> legPoints) {
    if (raw is! Map<String, Object?>) return null;

    final begin = _asInt(raw['begin_shape_index']) ?? 0;
    final end = _asInt(raw['end_shape_index']) ?? begin;

    final safeBegin = begin.clamp(
      0,
      legPoints.isEmpty ? 0 : legPoints.length - 1,
    );
    final safeEnd = end.clamp(
      safeBegin,
      legPoints.isEmpty ? 0 : legPoints.length - 1,
    );

    final geometry = legPoints.isEmpty
        ? const <LatLng>[]
        : legPoints.sublist(safeBegin, safeEnd + 1);

    final streets = raw['street_names'];
    final street = streets is List && streets.isNotEmpty
        ? streets.first.toString()
        : null;

    final type = _asInt(raw['type']) ?? 0;

    return RouteStep(
      maneuver: Maneuver(
        type: _typeFrom(type),
        modifier: _modifierFrom(type),
        instruction: (raw['instruction'] ?? '').toString(),
        coordinate: geometry.isNotEmpty
            ? geometry.first
            : (legPoints.isNotEmpty ? legPoints.first : const LatLng(0, 0)),
        streetName: street,
        bearingBefore: _asDouble(raw['begin_heading']),
        bearingAfter: _asDouble(raw['end_heading']),
        roundaboutExit: _asInt(raw['roundabout_exit_count']),
      ),
      distance: _kmToMetres(raw['length']) ?? 0,
      duration: _asDouble(raw['time']) ?? 0,
      geometry: geometry,
      // Only when the server actually said. Never derived, never guessed:
      // a wrong speed limit on screen is worse than none.
      speedLimit: _speedLimitFrom(raw),
      roadClass: raw['road_class']?.toString(),
    );
  }

  /// Kilometres per hour, as some deployments report, converted to m/s.
  double? _speedLimitFrom(Map<String, Object?> raw) {
    final limit = _asDouble(raw['speed_limit']);
    if (limit == null || limit <= 0) return null;
    return limit / 3.6;
  }

  /// Valhalla's maneuver type numbering, from its own documentation.
  ManeuverType _typeFrom(int type) => switch (type) {
    1 || 2 || 3 => ManeuverType.depart,
    4 || 5 || 6 => ManeuverType.destination,
    7 || 8 => ManeuverType.continueStraight,
    9 || 10 || 11 || 14 || 15 || 16 => ManeuverType.turn,
    12 || 13 => ManeuverType.uTurn,
    17 || 18 || 19 => ManeuverType.ramp,
    20 || 21 => ManeuverType.ramp,
    22 || 23 || 24 => ManeuverType.keep,
    25 => ManeuverType.merge,
    26 => ManeuverType.roundabout,
    27 => ManeuverType.roundaboutExit,
    >= 30 && <= 36 => ManeuverType.transit,
    0 => ManeuverType.unknown,
    _ => ManeuverType.unknown,
  };

  ManeuverModifier _modifierFrom(int type) => switch (type) {
    9 || 18 || 23 => ManeuverModifier.slightRight,
    10 || 20 => ManeuverModifier.right,
    11 => ManeuverModifier.sharpRight,
    12 || 13 => ManeuverModifier.uTurn,
    14 => ManeuverModifier.sharpLeft,
    15 || 21 => ManeuverModifier.left,
    16 || 19 || 24 => ManeuverModifier.slightLeft,
    7 || 8 || 17 || 22 => ManeuverModifier.straight,
    _ => ManeuverModifier.none,
  };

  /// The request body.
  ///
  /// Separate and testable, because "does this preference reach the server"
  /// is a question worth answering without a server.
  @visibleForTesting
  Map<String, Object?> body(RouteRequest request, {required int alternates}) {
    final costing = _costingFor(request.travelMode);
    if (costing == null) {
      throw RoutingFailure(RoutingProblem.travelModeUnsupported);
    }
    return _body(request, costing: costing, alternates: alternates);
  }

  Map<String, Object?> _body(
    RouteRequest request, {
    required String costing,
    required int alternates,
  }) {
    final preferences = capabilities.clamp(request.preferences);
    final options = <String, Object?>{};

    // Valhalla's "use_x" options are appetites, not switches: 0 means avoid
    // where reasonable rather than never, which is what a router can honestly
    // promise. A hard exclusion can make a destination unreachable.
    if (preferences.avoid.contains(RoadAvoidance.tolls)) {
      options['use_tolls'] = 0;
    }
    if (preferences.avoid.contains(RoadAvoidance.highways)) {
      options['use_highways'] = 0;
    }
    if (preferences.avoid.contains(RoadAvoidance.ferries)) {
      options['use_ferry'] = 0;
    }

    switch (preferences.priority) {
      case RoutePriority.shortest:
        options['shortest'] = true;
      case RoutePriority.economy:
        // Documented approximation, not fuel-optimal routing. Valhalla has no
        // consumption model; steadier, shorter, toll-free roads correlate
        // with lower use and that is the whole claim. See
        // [RoutePriority.economy].
        options.putIfAbsent('use_highways', () => 0.3);
        options.putIfAbsent('use_tolls', () => 0);
      case RoutePriority.fastest:
      case RoutePriority.balanced:
        break;
    }

    return {
      'locations': [
        {'lat': request.origin.latitude, 'lon': request.origin.longitude},
        {
          'lat': request.destination.latitude,
          'lon': request.destination.longitude,
        },
      ],
      'costing': costing,
      if (options.isNotEmpty) 'costing_options': {costing: options},
      'directions_options': const {'units': 'kilometers'},
      if (alternates > 0) 'alternates': alternates,
    };
  }

  /// Our travel modes, in Valhalla's vocabulary.
  ///
  /// Null means this provider will not attempt it — see [capabilities].
  String? _costingFor(TravelMode mode) => switch (mode) {
    TravelMode.walking => 'pedestrian',
    TravelMode.cycling => 'bicycle',
    TravelMode.car => 'auto',
    TravelMode.train => null,
  };

  RoutingFailure _failureFromBody(String body, int status) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error_code'] is int) {
        final code = decoded['error_code'] as int;

        // 442 no route, 443 no segment near origin, 444 near destination.
        if (code == 442) {
          return const RoutingFailure(RoutingProblem.noRouteFound);
        }
        if (code == 443 || code == 444) {
          return const RoutingFailure(RoutingProblem.destinationUnreachable);
        }
      }
    } catch (_) {
      // Fall through to the generic answer.
    }

    return RoutingFailure(RoutingProblem.malformedResponse, 'HTTP $status');
  }

  static double _lengthOf(List<RouteStep> steps) =>
      steps.fold(0.0, (sum, step) => sum + step.distance);

  static double _durationOf(List<RouteStep> steps) =>
      steps.fold(0.0, (sum, step) => sum + step.duration);

  static double? _kmToMetres(Object? value) {
    final km = _asDouble(value);
    return km == null ? null : km * 1000;
  }

  static double? _asDouble(Object? value) => switch (value) {
    final num n => n.toDouble(),
    final String s => double.tryParse(s),
    _ => null,
  };

  static int? _asInt(Object? value) => switch (value) {
    final num n => n.toInt(),
    final String s => int.tryParse(s),
    _ => null,
  };
}
