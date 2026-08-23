import 'package:latlong2/latlong.dart';

/// What a navigation session leaves behind on the trip it recorded.
///
/// Plain values on purpose. The recorder takes this and stores it; it never
/// sees a routing provider, a route, or a navigation controller, which is
/// what keeps the trip lifecycle free of the navigation layer.
///
/// Small on purpose too: coordinates, a name and four numbers. Never the
/// routing response, and never the planned geometry — the recorded GPS track
/// already says where the vehicle went, and keeping the plan's shape beside
/// it would double the storage to say something different.
class NavigationMetadata {
  const NavigationMetadata({
    this.destination,
    this.destinationName,
    this.plannedDistance,
    this.plannedDuration,
    this.finalPlannedDistance,
    this.finalPlannedDuration,
    this.rerouteCount = 0,
  });

  final LatLng? destination;
  final String? destinationName;

  /// What the first route promised: metres and seconds.
  final double? plannedDistance;
  final double? plannedDuration;

  /// What the last route promised, after any rerouting. Equal to the planned
  /// figures when the route was never replaced.
  final double? finalPlannedDistance;
  final double? finalPlannedDuration;

  final int rerouteCount;
}
