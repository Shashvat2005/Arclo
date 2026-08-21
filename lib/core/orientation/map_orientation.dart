import 'dart:math' as math;

import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:flutter/foundation.dart';

/// What the map is currently oriented by.
enum OrientationSource {
  /// North up. Where the map sits when nothing better is available.
  north,

  /// The direction the phone is pointing. Used while following without a trip
  /// in progress.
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
  /// Recording, or waiting to. The phone heading orients the map when no trip
  /// is running; a running trip is oriented by its course.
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
/// The precedence, in full:
///
/// | following | trip active | mode       | course usable | source   |
/// |-----------|-------------|------------|---------------|----------|
/// | no        | —           | —          | —             | manual   |
/// | yes       | yes         | —          | yes           | movement |
/// | yes       | yes         | —          | no            | movement²|
/// | yes       | no          | navigation | yes           | movement |
/// | yes       | no          | navigation | no            | compass¹ |
/// | yes       | no          | tracker    | —             | compass¹ |
///
/// ¹ or north, when the phone has never reported a heading.
/// ² the last course is held; a recording is never oriented by the handset.
class MapOrientationController extends ChangeNotifier {
  /// [now] exists so bearing staleness can be tested without waiting.
  MapOrientationController({DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  /// Below this speed the reported course is noise, so it is ignored (m/s).
  /// ~7 km/h: fast enough that the car is definitely under way.
  ///
  /// The car figure, and the default. A pedestrian never reaches it, so the
  /// travel mode supplies its own through [setTravelMode] — otherwise a walk
  /// would never orient the map at all.
  static const double minimumBearingSpeed = 2.0;

  /// A course older than this is stale — the car may have turned since.
  static const Duration bearingFreshness = Duration(seconds: 5);

  /// Smoothing applied to the movement bearing, as the weight given to each
  /// new reading. Low enough to settle GPS jitter, high enough to keep up with
  /// a real turn.
  static const double bearingSmoothing = 0.35;

  /// Smoothing for the phone heading. Lower than the bearing's: the
  /// magnetometer is noisier, and the whole map now turns with it.
  static const double compassSmoothing = 0.25;

  bool _following = true;
  MapUseMode _useMode = MapUseMode.tracker;
  TravelMode _travelMode = TravelMode.defaultMode;

  double _compassHeading = 0;
  bool _hasCompass = false;

  double? _smoothedBearing;
  DateTime? _bearingAt;
  bool _tracking = false;

  /// What the map is being used for.
  MapUseMode get useMode => _useMode;

  /// How the user is travelling. Only affects the speed above which a reported
  /// course is believed; following, the compass and recentring are untouched.
  TravelMode get travelMode => _travelMode;

  /// The speed a course has to exceed before it is trusted (m/s).
  double get activeMinimumBearingSpeed =>
      _travelMode.profile.minimumBearingSpeed;

  /// Switches the travel profile.
  ///
  /// Presentation only, like [setUseMode]: it never touches the trip, the
  /// location stream or the follow state. The last known bearing is kept —
  /// changing mode does not make the direction the vehicle was pointing
  /// untrue.
  void setTravelMode(TravelMode mode) {
    if (_travelMode == mode) return;
    _travelMode = mode;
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

  /// Smoothed movement bearing in degrees, or null when there is no
  /// trustworthy one.
  double? get movementBearing => _isBearingUsable ? _smoothedBearing : null;

  bool get isTracking => _tracking;

  /// What the map is following right now.
  ///
  /// While a trip is recording the phone heading is not a candidate at all.
  /// The handset moves around the cabin — picked up, put in a cradle, handed
  /// over — and none of that is the car changing direction, so letting it
  /// steer the map would turn the road under a driver who did nothing. A
  /// recording is course-up, or north-up before the first course arrives, and
  /// never phone-up.
  OrientationSource get source {
    if (!_following) return OrientationSource.manual;

    if (_tracking) {
      // The last known course is held rather than expired. A GPS gap of a few
      // seconds is normal, and swinging the map to north in the middle of one
      // would be a worse lie than a slightly old bearing.
      return _smoothedBearing == null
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
  double get headingUp => switch (source) {
    OrientationSource.movement => _smoothedBearing!,
    OrientationSource.compass => _compassHeading,
    OrientationSource.north => 0,
    // Not meaningful: the camera belongs to the user. [mapRotation] is null
    // in this state so nothing reads this.
    OrientationSource.manual => 0,
  };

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
  ///
  /// While a trip is running this is the course over ground, held through a
  /// stop rather than dropped, so a car waiting at a light keeps pointing the
  /// way it was going. Otherwise it is where the phone is pointing.
  double? get markerBearing {
    if (_tracking) return _smoothedBearing;
    if (_useMode == MapUseMode.navigation && _isBearingUsable) {
      return _smoothedBearing;
    }
    return _hasCompass ? _compassHeading : null;
  }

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

  /// Feeds a GPS fix's course and speed.
  ///
  /// A course is only taken seriously above [activeMinimumBearingSpeed]; Core
  /// Location reports a negative course when it has none. Below that the last
  /// good bearing is held rather than replaced, so a car waiting at a light
  /// keeps pointing the way it was going instead of spinning.
  void updateMovement({
    required double bearingDegrees,
    required double speed,
    required DateTime at,
  }) {
    if (!bearingDegrees.isFinite || bearingDegrees < 0) return;
    if (!speed.isFinite || speed < activeMinimumBearingSpeed) return;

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
  /// Ending a trip drops the movement bearing, so the map falls back to the
  /// phone heading rather than staying frozen on the last heading of the
  /// drive.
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
