import 'dart:math' as math;

import 'package:car_tracker/core/navigation/route_models.dart';
import 'package:latlong2/latlong.dart';

/// Where the vehicle is along a planned route.
class RouteProgress {
  const RouteProgress({
    required this.snapped,
    required this.deviation,
    required this.travelled,
    required this.remainingDistance,
    required this.remainingDuration,
    required this.stepIndex,
    required this.distanceToManeuver,
    this.nextManeuver,
    this.currentStep,
  });

  /// The point on the route nearest the vehicle.
  final LatLng snapped;

  /// How far the vehicle is from the route, in metres.
  final double deviation;

  /// Metres covered along the route so far.
  final double travelled;

  /// Metres still to go.
  final double remainingDistance;

  /// Seconds still to go, scaled from the route's own estimate.
  final double remainingDuration;

  /// Which step the vehicle is on.
  final int stepIndex;

  /// Metres to the end of the current step, which is where its maneuver
  /// happens.
  final double distanceToManeuver;

  /// The instruction coming up, or null once past the last one.
  final Maneuver? nextManeuver;

  final RouteStep? currentStep;

  /// How far through the route, 0 to 1.
  double get fraction {
    final total = travelled + remainingDistance;
    if (total <= 0) return 0;
    return (travelled / total).clamp(0.0, 1.0);
  }

  /// The speed limit where the vehicle is, if the backend reported one.
  double? get speedLimit => currentStep?.speedLimit;

  DateTime arrivalFrom(DateTime now) =>
      now.add(Duration(seconds: remainingDuration.round()));
}

/// Places the vehicle on the planned route.
///
/// Deliberately simple: nearest point on the route line, walked forward from
/// where the vehicle was last seen. That is enough to answer the four
/// questions guidance needs — which step, how far to the turn, how far left,
/// how far off — and it is honest about what it is.
///
/// It is **not** map matching. A real matcher considers the road graph, the
/// vehicle's heading and the plausibility of a transition between segments,
/// and would replace this class without changing anything above it. That is
/// the point of the seam: [NavigationController] asks for a [RouteProgress]
/// and does not care how it was arrived at.
class RouteProgressMatcher {
  RouteProgressMatcher({required RouteAlternative route, Distance? distance})
    : _route = route,
      _distance = distance ?? const Distance() {
    _buildIndex();
  }

  final RouteAlternative _route;
  final Distance _distance;

  /// Cumulative metres from the start of the route to each geometry point.
  final List<double> _cumulative = [];

  /// Which step each geometry segment belongs to.
  final List<int> _stepOfPoint = [];

  List<LatLng> get _points => _route.geometry;

  /// The last segment matched, so the search walks forward rather than
  /// jumping to the other side of a route that crosses itself.
  int _anchor = 0;

  /// How far back and forward of the anchor to look, in segments.
  ///
  /// Wide enough to survive a minute of lost signal at motorway speed,
  /// narrow enough that a route passing under itself does not snap to the
  /// wrong deck.
  static const int searchWindow = 250;

  double get totalDistance => _cumulative.isEmpty ? 0 : _cumulative.last;

  void _buildIndex() {
    _cumulative.clear();
    _stepOfPoint.clear();

    if (_points.isEmpty) return;

    // Which step owns each point, by walking the steps' own geometry lengths.
    var step = 0;
    var consumed = 0;

    for (var i = 0; i < _points.length; i++) {
      while (step < _route.steps.length - 1 &&
          i >= consumed + math.max(1, _route.steps[step].geometry.length - 1)) {
        consumed += math.max(1, _route.steps[step].geometry.length - 1);
        step++;
      }
      _stepOfPoint.add(step);
    }

    _cumulative.add(0);
    for (var i = 1; i < _points.length; i++) {
      _cumulative.add(
        _cumulative[i - 1] + _distance(_points[i - 1], _points[i]),
      );
    }
  }

  /// Resets the walk, for when the route is replaced.
  void reset() => _anchor = 0;

  /// Where [location] sits on the route.
  ///
  /// Returns null only for a route with no geometry, which a provider is not
  /// allowed to produce.
  RouteProgress? locate(LatLng location) {
    if (_points.length < 2) return null;

    final from = math.max(0, _anchor - searchWindow ~/ 5);
    final to = math.min(_points.length - 2, _anchor + searchWindow);

    var bestIndex = from;
    var bestDistance = double.infinity;
    var bestPoint = _points[from];
    var bestAlong = 0.0;

    for (var i = from; i <= to; i++) {
      final (point, along) = _project(location, _points[i], _points[i + 1]);
      final gap = _distance(location, point);

      if (gap < bestDistance) {
        bestDistance = gap;
        bestIndex = i;
        bestPoint = point;
        bestAlong = along;
      }
    }

    _anchor = bestIndex;

    final travelled =
        _cumulative[bestIndex] +
        bestAlong * (_cumulative[bestIndex + 1] - _cumulative[bestIndex]);

    final remaining = math.max(0.0, totalDistance - travelled);

    // The route's own duration, scaled by how much of it is left. Crude, and
    // the honest thing to do with an estimate the backend made for the whole
    // route: pretending to a better model would mean inventing speeds.
    final remainingDuration = totalDistance <= 0
        ? 0.0
        : _route.duration * (remaining / totalDistance);

    final stepIndex = _stepOfPoint[bestIndex];
    final step = stepIndex < _route.steps.length
        ? _route.steps[stepIndex]
        : null;

    return RouteProgress(
      snapped: bestPoint,
      deviation: bestDistance,
      travelled: travelled,
      remainingDistance: remaining,
      remainingDuration: remainingDuration,
      stepIndex: stepIndex,
      distanceToManeuver: _distanceToEndOfStep(stepIndex, travelled),
      // The instruction for the turn at the *end* of the current step, which
      // is what the driver needs to be told about.
      nextManeuver: stepIndex + 1 < _route.steps.length
          ? _route.steps[stepIndex + 1].maneuver
          : _route.steps.isEmpty
          ? null
          : _route.steps.last.maneuver,
      currentStep: step,
    );
  }

  /// Metres from [travelled] to where the current step ends.
  double _distanceToEndOfStep(int stepIndex, double travelled) {
    var end = totalDistance;

    for (var i = 0; i < _stepOfPoint.length; i++) {
      if (_stepOfPoint[i] > stepIndex) {
        end = _cumulative[i];
        break;
      }
    }

    return math.max(0.0, end - travelled);
  }

  /// The nearest point on segment `a`–`b` to [location], and how far along
  /// that segment it is, 0 to 1.
  ///
  /// Done in flat degrees with a cosine correction for longitude, which over
  /// a single route segment — tens of metres — is indistinguishable from the
  /// spherical answer and vastly cheaper. The distance that comes out is
  /// measured properly afterwards.
  (LatLng, double) _project(LatLng location, LatLng a, LatLng b) {
    final scale = math.cos(location.latitude * math.pi / 180);

    final ax = a.longitude * scale;
    final ay = a.latitude;
    final bx = b.longitude * scale;
    final by = b.latitude;
    final px = location.longitude * scale;
    final py = location.latitude;

    final dx = bx - ax;
    final dy = by - ay;
    final lengthSquared = dx * dx + dy * dy;

    if (lengthSquared == 0) return (a, 0);

    final t = (((px - ax) * dx + (py - ay) * dy) / lengthSquared).clamp(
      0.0,
      1.0,
    );

    return (LatLng(ay + t * dy, (ax + t * dx) / scale), t);
  }
}
