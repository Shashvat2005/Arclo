import 'package:car_tracker/models/location_point.dart';
import 'package:latlong2/latlong.dart';

/// Splits a stored route wherever the recording lost track of the vehicle.
///
/// A polyline always assumes a straight line between consecutive points, which
/// is fine at a one-second cadence and a lie across a tunnel, a GPS outage or
/// an app that was killed and resumed twenty minutes later. Drawing that lie
/// is how a route grows a long straight arm through the countryside.
///
/// The test is deliberately two-sided, because a long time gap on its own is
/// perfectly normal: a car parked for half an hour produces no accepted route
/// points at all, and joining the fix before it to the fix after it is
/// correct — the vehicle really did stay there. Only when a long silence is
/// paired with real displacement is the path between the two genuinely
/// unknown, and only then is the line withheld.
class RouteGap {
  const RouteGap._();

  /// A silence longer than this is suspicious, but not on its own a gap.
  static const Duration minimumGapDuration = Duration(seconds: 90);

  /// Metres of displacement across that silence before the path between the
  /// two fixes counts as unknown.
  static const double minimumGapDistance = 250;

  static const Distance _distance = Distance();

  /// Whether the path between two consecutive stored points is unknown.
  static bool isGap(LocationPoint from, LocationPoint to) {
    final elapsed = to.timestamp.difference(from.timestamp);
    if (elapsed < minimumGapDuration) return false;

    return _distance(from.latLng, to.latLng) >= minimumGapDistance;
  }
}

/// Breaks [points] into the runs that can honestly be drawn as a line.
///
/// Returns one list per continuous stretch, in order. A route with no gaps
/// comes back as a single segment; an empty route comes back empty. Single
/// points are kept as their own segment so callers can decide whether a lone
/// fix is worth marking — nothing is silently dropped.
List<List<LatLng>> splitRouteAtGaps(List<LocationPoint> points) {
  if (points.isEmpty) return const [];

  final segments = <List<LatLng>>[];
  var current = <LatLng>[points.first.latLng];

  for (var i = 1; i < points.length; i++) {
    if (RouteGap.isGap(points[i - 1], points[i])) {
      segments.add(current);
      current = <LatLng>[];
    }
    current.add(points[i].latLng);
  }

  segments.add(current);
  return segments;
}
