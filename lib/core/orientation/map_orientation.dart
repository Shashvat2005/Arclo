import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

/// What the map is currently oriented by.
enum OrientationSource {
  /// North up. Where the map sits when nothing better is available.
  north,

  /// The direction the phone is pointing. Used for idle tracking.
  compass,

  /// The direction the vehicle is travelling. Outranks the compass: while
  /// driving, the road ahead matters more than which way the handset is held.
  movement,

  /// The user has panned the map, so the camera is theirs and nothing here
  /// may rotate it.
  manual,
}

/// What the map is being used for, which changes how a heading is chosen.
///
/// Kept here rather than as a boolean on the screen so the precedence rules
/// stay in one place. A third mode — following a calculated route — is what
/// this exists to make room for, and it will read the same way: another branch
/// in [MapOrientationController.source], not another controller.
enum MapUseMode {
  /// Recording follows the course. Idle tracking uses the phone heading.
  tracker,

  /// Driving. Prefers the direction of travel whenever one is known, whether
  /// or not a trip happens to be recording, and falls back to the phone
  /// heading at a standstill.
  navigation,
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
/// On top of those sits **following**, which is the map behaviour people know
/// from Google Maps: the camera stays on the vehicle and turns with it until
/// the user drags the map away, and the recentre control brings it back.
/// Owning all of it in one object is what keeps the precedence rules in a
/// single place instead of spread across booleans in a widget.
///
/// A recording holds its last known course through stops and GPS gaps.
class MapOrientationController extends ChangeNotifier {
  /// [now] exists so bearing staleness can be tested without waiting.
  MapOrientationController({DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  /// Below this speed the reported course is noise, so it is ignored (m/s).
  /// ~7 km/h: fast enough that the car is definitely under way.
  ///
  static const double minimumBearingSpeed = 2.0;

  /// A course older than this is stale — the car may have turned since.
  static const Duration bearingFreshness = Duration(seconds: 5);

  static const double _maxCourseUncertainty = 25;
  static const double _courseDeadband = 5;
  static const double _minimumDisplacement = 3;
  static const int _maxCourseFixes = 6;
  static const Duration _courseHistory = Duration(seconds: 10);
  static const Distance _distance = Distance(
    roundResult: false,
    calculator: Haversine(),
  );

  /// Smoothing for the phone heading. Lower than the bearing's: the
  /// magnetometer is noisier, and the whole map now turns with it.
  static const double compassSmoothing = 0.25;

  bool _following = true;
  MapUseMode _useMode = MapUseMode.tracker;
  double _minimumBearingSpeed = minimumBearingSpeed;

  double _compassHeading = 0;
  bool _hasCompass = false;

  double? _course;
  DateTime? _bearingAt;
  DateTime? _lastMovementFixAt;
  final _courseFixes = <({LatLng position, double accuracy, DateTime at})>[];
  bool _tracking = false;

  /// What the map is being used for.
  MapUseMode get useMode => _useMode;

  double get activeMinimumBearingSpeed => _minimumBearingSpeed;

  /// Applies the recording preference to subsequent GPS course readings.
  void setMinimumBearingSpeed(double speed) {
    if (_minimumBearingSpeed == speed) return;
    _minimumBearingSpeed = speed;
    notifyListeners();
  }

  /// Switches between the tracker and navigation policies.
  ///
  /// Presentation only: it never touches the trip, the location stream or the
  /// follow state, so changing mode mid-drive cannot disturb a recording.
  void setUseMode(MapUseMode mode) {
    if (_useMode == mode) return;
    _useMode = mode;
    notifyListeners();
  }

  /// Whether the camera is tied to the vehicle.
  ///
  /// True until the user drags the map, and true again once they tap recentre.
  bool get isFollowing => _following;

  /// Latest device compass heading in degrees, smoothed.
  double get compassHeading => _compassHeading;

  /// Whether the phone has ever reported a heading.
  ///
  /// Deliberately not time-based. The compass stream only emits on change, so
  /// a phone lying still on a table sends nothing for minutes — treating that
  /// silence as a stale reading would swing the map back to north while the
  /// user was looking straight at it.
  bool get hasCompassHeading => _hasCompass;

  /// Estimated movement bearing in degrees, or null when no course is fresh.
  double? get movementBearing => _isBearingUsable ? _course : null;

  bool get usesMovementHeading => _headingSource == OrientationSource.movement;

  bool get isTracking => _tracking;

  /// What the map is following right now.
  OrientationSource get source =>
      _following ? _headingSource : OrientationSource.manual;

  OrientationSource get _headingSource {
    if (_tracking) {
      // The last known course is held rather than expired. A GPS gap of a few
      // seconds is normal, and swinging the map to north in the middle of one
      // would be a worse lie than a slightly old bearing.
      return _course == null
          ? OrientationSource.north
          : OrientationSource.movement;
    }

    // Navigation without a recording: the direction of travel still wins while
    // the vehicle is actually moving, and only a stale course hands the map
    // back to the phone. Staleness is enforced here, unlike during a
    // recording, because nothing else guarantees a course is still current.
    if (_useMode == MapUseMode.navigation && _isBearingUsable) {
      return OrientationSource.movement;
    }

    if (_hasCompass) return OrientationSource.compass;
    return OrientationSource.north;
  }

  /// The bearing that should appear at the top of the screen.
  double get headingUp => _following ? (markerBearing ?? 0) : 0;

  /// The value to hand `MapController.rotate`, or **null to leave the camera
  /// alone** because the user has positioned it themselves.
  ///
  /// Negative because of how flutter_map defines rotation: verified against
  /// the package, a rotation of +90 puts north at the right of the screen,
  /// which means the bearing shown at the top is the negation of the rotation.
  /// So to put [headingUp] at the top, rotate by its negative.
  double? get mapRotation => _following ? normalizeDegrees(-headingUp) : null;

  /// The car marker's rotation, in degrees clockwise from map north.
  ///
  /// Just the true real-world direction: flutter_map rotates the whole marker
  /// layer with the camera, so a marker child already turns with the map and
  /// must not be corrected for the rotation a second time. While following,
  /// the camera is turned by exactly this amount, which is what leaves the car
  /// pointing at the top of the screen; once the user pans away the camera
  /// stops turning and the same value correctly shows the car angled against
  /// the map they are looking at.
  double? get markerBearing => switch (_headingSource) {
    OrientationSource.movement => _course,
    OrientationSource.compass => _compassHeading,
    _ => null,
  };

  /// Ties the camera back to the vehicle.
  ///
  /// The caller still has to move the map; this settles what the orientation
  /// becomes once it gets there.
  void recenter() {
    if (_following) return;
    _following = true;
    notifyListeners();
  }

  /// The user dragged the map, so following stops until they ask for it back.
  void stopFollowing() {
    if (!_following) return;
    _following = false;
    notifyListeners();
  }

  /// Feeds a device compass reading.
  void updateCompass(double headingDegrees) {
    if (!headingDegrees.isFinite) return;

    final normalized = normalizeDegrees(headingDegrees);

    // The first reading snaps, so the map does not have to ease in from an
    // arbitrary north on the way up.
    if (!_hasCompass) {
      _hasCompass = true;
      _compassHeading = normalized;
      notifyListeners();
      return;
    }

    if (angleDelta(_compassHeading, normalized).abs() < 0.5) return;

    // Kept whether or not the map is following: the dial on screen stays live
    // either way, and only [source] decides whether the map turns with it.
    _compassHeading = blendDegrees(
      _compassHeading,
      normalized,
      compassSmoothing,
    );
    notifyListeners();
  }

  /// Uses a reliable platform course or estimates one from consistent GPS
  /// displacement. At a stop the last reliable direction is held.
  void updateMovement({
    required double bearingDegrees,
    required double speed,
    required DateTime at,
    double? bearingAccuracy,
    LatLng? position,
    double? horizontalAccuracy,
  }) {
    final lastFixAt = _lastMovementFixAt;
    if (lastFixAt != null && at.isBefore(lastFixAt)) return;
    _lastMovementFixAt = at;

    final speedKnown = speed.isFinite && speed >= 0;
    if (speedKnown && speed < activeMinimumBearingSpeed) {
      _courseFixes.clear();
      return;
    }

    if (position != null &&
        position.latitude.abs() <= 90 &&
        position.longitude.abs() <= 180 &&
        horizontalAccuracy != null &&
        horizontalAccuracy.isFinite &&
        horizontalAccuracy > 0) {
      _courseFixes.removeWhere((fix) => at.difference(fix.at) > _courseHistory);
      if (_courseFixes.isNotEmpty && _courseFixes.last.at == at) {
        _courseFixes.removeLast();
      }
      _courseFixes.add((
        position: position,
        accuracy: horizontalAccuracy,
        at: at,
      ));
      if (_courseFixes.length > _maxCourseFixes) _courseFixes.removeAt(0);
    }

    final bearingValid = bearingDegrees.isFinite && bearingDegrees >= 0;
    final previous = _course;
    // Geolocator also emits zero when the platform has no accuracy estimate.
    final reliablePlatformCourse =
        speedKnown &&
        bearingValid &&
        bearingAccuracy != null &&
        bearingAccuracy > 0 &&
        bearingAccuracy <= _maxCourseUncertainty;
    final legacyCourse =
        position == null &&
        bearingAccuracy == null &&
        speedKnown &&
        bearingValid;
    final double? candidate;
    if (reliablePlatformCourse) {
      candidate = normalizeDegrees(bearingDegrees);
    } else if (legacyCourse) {
      // Callers that only have a bearing and speed can still supply a course.
      final incoming = normalizeDegrees(bearingDegrees);
      candidate = previous == null
          ? incoming
          : blendDegrees(previous, incoming, 0.35);
    } else {
      candidate = _courseFixes.isNotEmpty && _courseFixes.last.at == at
          ? _courseFromDisplacement()
          : null;
    }
    if (candidate == null) return;

    final wasFresh = _isBearingUsable;
    _bearingAt = at;
    if (previous != null && !legacyCourse) {
      final change = angleDelta(previous, candidate).abs();
      final deadband = reliablePlatformCourse
          ? math.max(_courseDeadband, bearingAccuracy * 0.5)
          : _courseDeadband;
      if (change < deadband) {
        if (!wasFresh) notifyListeners();
        return;
      }
      if (reliablePlatformCourse && change >= 40 && _courseFixes.isNotEmpty) {
        // A known turn starts a fresh displacement window.
        final latest = _courseFixes.last;
        _courseFixes.clear();
        if (latest.at == at) _courseFixes.add(latest);
      }
    }
    _course = candidate;
    notifyListeners();
  }

  double? _courseFromDisplacement() {
    final fixes = _courseFixes;
    final end = fixes.last;
    // Prefer the shortest recent span with enough movement. An intermediate
    // fix must confirm the direction so a single GPS jump can't turn the map.
    for (var i = fixes.length - 3; i >= 0; i--) {
      final start = fixes[i];
      final metres = _distance(start.position, end.position);
      final uncertainty = math.sqrt(
        start.accuracy * start.accuracy + end.accuracy * end.accuracy,
      );
      final seconds = end.at.difference(start.at).inMilliseconds / 1000;
      if (metres < math.max(_minimumDisplacement, uncertainty) ||
          seconds <= 0 ||
          metres / seconds < activeMinimumBearingSpeed) {
        continue;
      }
      final course = _distance.bearing(start.position, end.position);
      final leg = metres * 0.2;
      for (var j = i + 1; j < fixes.length - 1; j++) {
        final middle = fixes[j].position;
        if (_distance(start.position, middle) >= leg &&
            _distance(middle, end.position) >= leg &&
            angleDelta(
                  course,
                  _distance.bearing(start.position, middle),
                ).abs() <=
                40 &&
            angleDelta(course, _distance.bearing(middle, end.position)).abs() <=
                40) {
          return normalizeDegrees(course);
        }
      }
    }
    return null;
  }

  /// Called when tracking starts or stops.
  ///
  /// Ending a trip drops the movement bearing, so the map falls back to the
  /// phone heading rather than staying frozen on the last heading of the
  /// drive.
  void setTracking(bool tracking) {
    if (_tracking == tracking) return;
    _tracking = tracking;
    _courseFixes.clear();
    if (!tracking) {
      _course = null;
      _bearingAt = null;
    }
    notifyListeners();
  }

  bool get _isBearingUsable {
    final at = _bearingAt;
    if (_course == null || at == null) return false;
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
