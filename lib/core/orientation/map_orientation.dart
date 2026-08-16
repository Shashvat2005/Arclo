import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// What the map is currently oriented by.
enum OrientationSource {
  /// North up. The default, and where the map returns when nothing better is
  /// available.
  north,

  /// The direction the phone is pointing, because the user linked the compass.
  compass,

  /// The direction the vehicle is travelling. Outranks the compass: while
  /// driving, the road ahead matters more than which way the handset is held.
  movement,
}

/// Turns compass headings and GPS courses into one map rotation.
///
/// Two different things feed this and must not be confused:
///
///  * the **device compass heading** — where the phone is pointing, from the
///    magnetometer, meaningful whether or not the car is moving;
///  * the **movement bearing** — the vehicle's course over ground, from GPS,
///    meaningless below walking pace.
///
/// Owning both in one object is what keeps the precedence rules in a single
/// place instead of spread across booleans in a widget.
class MapOrientationController extends ChangeNotifier {
  /// [now] exists so bearing staleness can be tested without waiting.
  MapOrientationController({DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  /// Below this speed the reported course is noise, so it is ignored (m/s).
  /// ~7 km/h: fast enough that the car is definitely under way.
  static const double minimumBearingSpeed = 2.0;

  /// A course older than this is stale — the car may have turned since.
  static const Duration bearingFreshness = Duration(seconds: 5);

  /// Smoothing applied to the movement bearing, as the weight given to each
  /// new reading. Low enough to settle GPS jitter, high enough to keep up with
  /// a real turn.
  static const double bearingSmoothing = 0.35;

  bool _compassLinked = false;
  double _compassHeading = 0;

  double? _smoothedBearing;
  DateTime? _bearingAt;
  bool _tracking = false;

  /// Whether the user has linked the map to the device compass.
  bool get compassLinked => _compassLinked;

  /// Latest device compass heading in degrees.
  double get compassHeading => _compassHeading;

  /// Smoothed movement bearing in degrees, or null when there is no
  /// trustworthy one.
  double? get movementBearing => _isBearingUsable ? _smoothedBearing : null;

  bool get isTracking => _tracking;

  /// What the map is following right now.
  OrientationSource get source {
    if (_tracking && _isBearingUsable) return OrientationSource.movement;
    if (_compassLinked) return OrientationSource.compass;
    return OrientationSource.north;
  }

  /// The bearing that should appear at the top of the screen.
  double get headingUp => switch (source) {
    OrientationSource.movement => _smoothedBearing!,
    OrientationSource.compass => _compassHeading,
    OrientationSource.north => 0,
  };

  /// The value to hand `MapController.rotate`.
  ///
  /// Negative because of how flutter_map defines rotation: verified against
  /// the package, a rotation of +90 puts north at the right of the screen,
  /// which means the bearing shown at the top is the negation of the rotation.
  /// So to put [headingUp] at the top, rotate by its negative.
  double get mapRotation => normalizeDegrees(-headingUp);

  /// The car marker's rotation, in degrees clockwise from the top of the map.
  ///
  /// Just the true bearing: flutter_map rotates the whole marker layer with
  /// the camera, so a marker child already turns with the map and must not be
  /// corrected for the rotation a second time.
  double? get markerBearing => _smoothedBearing;

  /// Toggles compass linking. Returns the new state.
  bool toggleCompassLink() {
    _compassLinked = !_compassLinked;
    notifyListeners();
    return _compassLinked;
  }

  void setCompassLinked(bool linked) {
    if (_compassLinked == linked) return;
    _compassLinked = linked;
    notifyListeners();
  }

  /// Feeds a device compass reading.
  void updateCompass(double headingDegrees) {
    if (!headingDegrees.isFinite) return;

    final normalized = normalizeDegrees(headingDegrees);
    if ((normalized - _compassHeading).abs() < 0.5) return;

    // Kept whether or not the compass is linked: the dial on screen stays
    // live either way, and only [source] decides whether the map follows it.
    _compassHeading = normalized;
    notifyListeners();
  }

  /// Feeds a GPS fix's course and speed.
  ///
  /// A course is only taken seriously above [minimumBearingSpeed]; Core
  /// Location reports a negative course when it has none. Below that the last
  /// good bearing is held rather than replaced, so a car waiting at a light
  /// keeps pointing the way it was going instead of spinning.
  void updateMovement({
    required double bearingDegrees,
    required double speed,
    required DateTime at,
  }) {
    if (!bearingDegrees.isFinite || bearingDegrees < 0) return;
    if (!speed.isFinite || speed < minimumBearingSpeed) return;

    final incoming = normalizeDegrees(bearingDegrees);
    final previous = _smoothedBearing;

    _smoothedBearing = previous == null
        ? incoming
        : blendDegrees(previous, incoming, bearingSmoothing);
    _bearingAt = at;

    notifyListeners();
  }

  /// Called when tracking starts or stops.
  ///
  /// Ending a trip drops the movement bearing, so the map falls back to
  /// whatever the compass state says it should be — linked or north-up —
  /// rather than staying frozen on the last heading of the drive.
  void setTracking(bool tracking) {
    if (_tracking == tracking) return;
    _tracking = tracking;
    if (!tracking) {
      _smoothedBearing = null;
      _bearingAt = null;
    }
    notifyListeners();
  }

  bool get _isBearingUsable {
    final at = _bearingAt;
    if (_smoothedBearing == null || at == null) return false;
    return _now().difference(at) <= bearingFreshness;
  }

  /// Wraps any angle into [0, 360).
  static double normalizeDegrees(double degrees) {
    final wrapped = degrees % 360;
    return wrapped < 0 ? wrapped + 360 : wrapped;
  }

  /// Shortest signed difference from [from] to [to], in (-180, 180].
  ///
  /// This is what makes 359° to 1° a 2° turn rather than a 358° spin.
  static double angleDelta(double from, double to) {
    final delta = (to - from + 540) % 360 - 180;
    return delta == -180 ? 180 : delta;
  }

  /// Interpolates between two angles the short way round.
  static double blendDegrees(double from, double to, double weight) {
    final blended = from + angleDelta(from, to) * weight;
    return normalizeDegrees(blended);
  }

  /// Degrees to radians, for widgets that rotate.
  static double toRadians(double degrees) => degrees * math.pi / 180.0;
}
