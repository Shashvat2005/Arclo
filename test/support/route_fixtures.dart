import 'package:car_tracker/core/navigation/route_models.dart';
import 'package:latlong2/latlong.dart';

/// Routes built by hand, so a test can state exactly what it is asserting.

/// A straight line east from [start], [count] points [spacing] metres apart.
///
/// East rather than north so latitude stays constant and the geometry is easy
/// to reason about at a glance.
List<LatLng> straightLine({
  LatLng? start,
  int count = 11,
  double spacing = 100,
}) {
  final origin = start ?? const LatLng(28.6, 77.2);
  const distance = Distance();

  return [
    for (var i = 0; i < count; i++)
      distance.offset(origin, spacing * i, 90),
  ];
}

Maneuver maneuverAt(
  LatLng point, {
  ManeuverType type = ManeuverType.turn,
  ManeuverModifier modifier = ManeuverModifier.left,
  String instruction = 'Turn left',
  String? street,
  int? roundaboutExit,
}) {
  return Maneuver(
    type: type,
    modifier: modifier,
    instruction: instruction,
    coordinate: point,
    streetName: street,
    roundaboutExit: roundaboutExit,
  );
}

/// A route split into [stepCount] equal steps along [geometry].
RouteAlternative routeFrom(
  List<LatLng> geometry, {
  int stepCount = 2,
  double? duration,
  double? speedLimit,
  String id = 'r1',
  String? label,
}) {
  const distance = Distance();

  var total = 0.0;
  for (var i = 1; i < geometry.length; i++) {
    total += distance(geometry[i - 1], geometry[i]);
  }

  final perStep = (geometry.length - 1) ~/ stepCount;
  final steps = <RouteStep>[];

  for (var s = 0; s < stepCount; s++) {
    final from = s * perStep;
    final to = s == stepCount - 1 ? geometry.length - 1 : (s + 1) * perStep;
    final slice = geometry.sublist(from, to + 1);

    var length = 0.0;
    for (var i = 1; i < slice.length; i++) {
      length += distance(slice[i - 1], slice[i]);
    }

    steps.add(
      RouteStep(
        maneuver: maneuverAt(
          slice.first,
          type: s == 0 ? ManeuverType.depart : ManeuverType.turn,
          modifier: s == 0 ? ManeuverModifier.none : ManeuverModifier.left,
          instruction: s == 0 ? 'Head east' : 'Turn left',
          street: 'Step $s Road',
        ),
        distance: length,
        duration: (duration ?? total / 10) / stepCount,
        geometry: slice,
        speedLimit: speedLimit,
      ),
    );
  }

  return RouteAlternative(
    id: id,
    label: label,
    summary: RouteSummary(
      distance: total,
      duration: duration ?? total / 10,
    ),
    geometry: geometry,
    steps: steps,
  );
}
