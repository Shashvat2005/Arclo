import 'package:car_tracker/core/navigation/route_preferences.dart';
import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:latlong2/latlong.dart';

/// What kind of turn a step asks for.
///
/// A closed vocabulary the UI draws icons and sentences from. Every backend
/// has its own numbering; translating into this at the provider boundary is
/// what keeps Valhalla's integers out of the widgets.
enum ManeuverType {
  depart,
  turn,
  fork,
  merge,
  roundabout,
  roundaboutExit,
  ramp,
  keep,
  uTurn,
  continueStraight,
  destination,
  transit,
  unknown,
}

/// Which way, for the turns that have a side.
enum ManeuverModifier {
  left,
  slightLeft,
  sharpLeft,
  right,
  slightRight,
  sharpRight,
  straight,
  uTurn,
  none,
}

/// One instruction, with everything the UI needs to say and draw it.
class Maneuver {
  const Maneuver({
    required this.type,
    required this.modifier,
    required this.instruction,
    required this.coordinate,
    this.streetName,
    this.bearingBefore,
    this.bearingAfter,
    this.roundaboutExit,
  });

  final ManeuverType type;
  final ManeuverModifier modifier;

  /// The sentence the backend produced, e.g. "Turn left onto University Road".
  final String instruction;

  /// Where the turn happens.
  final LatLng coordinate;

  final String? streetName;
  final double? bearingBefore;
  final double? bearingAfter;

  /// Which exit to take, for roundabouts that say.
  final int? roundaboutExit;

  /// A short label for the guidance card, above the distance.
  ///
  /// The backend's full sentence usually repeats the street name that the
  /// card shows on its own line, so the card gets the verb and the card
  /// handles the rest.
  String get shortInstruction {
    if (type == ManeuverType.destination) return 'Arrive';
    if (type == ManeuverType.roundabout ||
        type == ManeuverType.roundaboutExit) {
      final exit = roundaboutExit;
      return exit == null ? 'At the roundabout' : 'Take exit $exit';
    }

    return switch (modifier) {
      ManeuverModifier.left => 'Turn left',
      ManeuverModifier.slightLeft => 'Slight left',
      ManeuverModifier.sharpLeft => 'Sharp left',
      ManeuverModifier.right => 'Turn right',
      ManeuverModifier.slightRight => 'Slight right',
      ManeuverModifier.sharpRight => 'Sharp right',
      ManeuverModifier.uTurn => 'Make a U-turn',
      ManeuverModifier.straight || ManeuverModifier.none => switch (type) {
        ManeuverType.depart => 'Start',
        ManeuverType.merge => 'Merge',
        ManeuverType.fork => 'Keep going',
        ManeuverType.ramp => 'Take the ramp',
        ManeuverType.keep => 'Keep ahead',
        _ => 'Continue',
      },
    };
  }
}

/// One leg of the route between two maneuvers.
class RouteStep {
  const RouteStep({
    required this.maneuver,
    required this.distance,
    required this.duration,
    required this.geometry,
    this.speedLimit,
    this.roadClass,
  });

  final Maneuver maneuver;

  /// Metres from this maneuver to the next.
  final double distance;

  /// Seconds.
  final double duration;

  /// The shape of this step, in order.
  final List<LatLng> geometry;

  /// Metres per second, only where the backend actually reported one.
  final double? speedLimit;

  /// `motorway`, `residential`, … where the backend says.
  final String? roadClass;
}

/// Distance and time for a whole route.
class RouteSummary {
  const RouteSummary({required this.distance, required this.duration});

  /// Metres.
  final double distance;

  /// Seconds.
  final double duration;

  /// When you would arrive leaving at [from].
  DateTime arrivalFrom(DateTime from) =>
      from.add(Duration(seconds: duration.round()));
}

/// Something the backend wants the user to know about a route.
class RouteWarning {
  const RouteWarning(this.message);

  final String message;
}

/// One route the backend offered.
class RouteAlternative {
  const RouteAlternative({
    required this.id,
    required this.summary,
    required this.geometry,
    required this.steps,
    this.label,
    this.warnings = const [],
  });

  final String id;
  final RouteSummary summary;

  /// The full line, ready to draw.
  final List<LatLng> geometry;

  final List<RouteStep> steps;

  /// "Fastest", "Shorter" — how this one differs from the others.
  final String? label;

  final List<RouteWarning> warnings;

  double get distance => summary.distance;
  double get duration => summary.duration;

  /// Every maneuver, in order.
  List<Maneuver> get maneuvers => [for (final step in steps) step.maneuver];

  /// Whether any step carries a speed limit.
  bool get hasSpeedLimits => steps.any((step) => step.speedLimit != null);
}

/// What the app asked the routing backend for.
class RouteRequest {
  const RouteRequest({
    required this.origin,
    required this.destination,
    required this.travelMode,
    this.preferences = const RoutePreferences(),
    this.alternatives = false,
    this.destinationName,
  });

  final LatLng origin;
  final LatLng destination;
  final TravelMode travelMode;
  final RoutePreferences preferences;

  /// Whether to ask for more than one route.
  final bool alternatives;

  final String? destinationName;

  RouteRequest copyWith({LatLng? origin, bool? alternatives}) => RouteRequest(
    origin: origin ?? this.origin,
    destination: destination,
    travelMode: travelMode,
    preferences: preferences,
    alternatives: alternatives ?? this.alternatives,
    destinationName: destinationName,
  );
}

/// What came back.
///
/// The only routing type the UI ever sees. No backend's JSON shape, no field
/// names from anyone's API — a second routing provider slots in by producing
/// one of these.
class RouteResult {
  const RouteResult({
    required this.request,
    required this.routes,
    this.warnings = const [],
  });

  final RouteRequest request;

  /// Best first. Never empty — a backend with no route reports a failure
  /// instead, so callers do not have to handle an empty success.
  final List<RouteAlternative> routes;

  final List<RouteWarning> warnings;

  RouteAlternative get best => routes.first;

  LatLng get origin => request.origin;
  LatLng get destination => request.destination;

  bool get hasAlternatives => routes.length > 1;
}
