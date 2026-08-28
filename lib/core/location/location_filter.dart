import 'package:car_tracker/core/location/location_quality.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:geolocator/geolocator.dart';

/// Why a fix was or was not added to the stored route.
enum FilterResultType {
  accepted,
  poorAccuracy,
  duplicate,
  tooClose,
  invalidTimestamp,
  unrealisticSpeed,

  /// The fix moved further than the vehicle could have, judged against the
  /// time elapsed and the speed the fix itself reports. A teleport.
  implausibleJump,

  /// The fix moved, but by less than its own uncertainty, so the movement
  /// cannot be told apart from noise in the position.
  uncertainMovement,
}

/// The outcome of processing one fix.
///
/// Two separate questions, deliberately kept apart:
///
///  * [accepted] — should this become a stored route point? Only points that
///    advance the route qualify, because the route is what distance is
///    measured from.
///  * [isUsableObservation] — does this fix tell us anything at all? A fix
///    taken while parked is rejected for the route yet is exactly what stop
///    detection, GPS quality, and heading need.
///
/// Discarding the second because of the first is how stationary time used to
/// vanish from a trip.
class FilterResult {
  const FilterResult({
    required this.type,
    required this.observation,
    required this.assessment,
  });

  final FilterResultType type;

  /// The fix, always present, whether or not it joined the route.
  final LocationPoint observation;

  /// What the app can trust about this fix.
  final LocationAssessment assessment;

  bool get accepted => type == FilterResultType.accepted;

  /// The stored route point, or null when the fix did not join the route.
  LocationPoint? get point => accepted ? observation : null;

  /// True when the fix carries usable position information, regardless of
  /// whether it advanced the route.
  bool get isUsableObservation => assessment.isUsable;

  LocationQuality get quality => assessment.quality;
}

/// Configuration used by the location filter.
class FilterSettings {
  /// Maximum horizontal accuracy, in metres, for a fix to join the route.
  ///
  /// Only gates route membership. A fix beyond it is still reported as an
  /// observation and still feeds stop detection and quality reporting.
  final double maxAccuracy;

  /// Minimum movement required before a fix joins the route (metres).
  final double minMovementDistance;

  /// Maximum plausible speed (m/s).
  final double maxSpeed;

  /// Minimum time between accepted route points.
  final Duration minTimeBetweenPoints;

  /// How much of a fix's own accuracy radius it must move before that movement
  /// counts as real.
  ///
  /// This is what stops a poor fix from drawing a spike. A reading accurate to
  /// 50 m sits anywhere inside a 50 m circle, so a 10 m "movement" between two
  /// such readings says nothing — the vehicle may not have moved at all. At 1.0
  /// the fix has to move further than its own uncertainty before the route
  /// believes it, which leaves an accurate fix governed by
  /// [minMovementDistance] exactly as before and only tightens as the sensor
  /// degrades.
  final double accuracyMovementFactor;

  /// How far above the speed a fix reports its implied speed may go before the
  /// displacement is treated as a jump rather than travel.
  ///
  /// Implied speed is distance over elapsed time between accepted points, and
  /// it is noisy at short intervals, so this is deliberately generous. It only
  /// has to catch the case the absolute [maxSpeed] cap misses: a jump that is
  /// impossible for a car but under 252 km/h.
  final double impliedSpeedFactor;

  /// Slack added to the implied-speed allowance (m/s), so that a fix reporting
  /// a standstill is not held to exactly zero movement.
  final double impliedSpeedSlack;

  const FilterSettings({
    this.maxAccuracy = 20.0,
    this.minMovementDistance = 5.0,
    this.maxSpeed = 70.0,
    this.minTimeBetweenPoints = const Duration(milliseconds: 500),
    this.accuracyMovementFactor = 1.0,
    this.impliedSpeedFactor = 3.0,
    this.impliedSpeedSlack = 5.0,
  });

  FilterSettings copyWith({
    double? maxAccuracy,
    double? minMovementDistance,
    double? maxSpeed,
    Duration? minTimeBetweenPoints,
    double? accuracyMovementFactor,
    double? impliedSpeedFactor,
    double? impliedSpeedSlack,
  }) {
    return FilterSettings(
      maxAccuracy: maxAccuracy ?? this.maxAccuracy,
      minMovementDistance: minMovementDistance ?? this.minMovementDistance,
      maxSpeed: maxSpeed ?? this.maxSpeed,
      minTimeBetweenPoints: minTimeBetweenPoints ?? this.minTimeBetweenPoints,
      accuracyMovementFactor:
          accuracyMovementFactor ?? this.accuracyMovementFactor,
      impliedSpeedFactor: impliedSpeedFactor ?? this.impliedSpeedFactor,
      impliedSpeedSlack: impliedSpeedSlack ?? this.impliedSpeedSlack,
    );
  }
}

/// Decides which fixes become route points, and grades every fix on the way
/// through.
///
/// One pipeline: everything downstream — the route, stop detection, GPS
/// quality, the map — reads this filter's results rather than opening its own
/// location stream.
class LocationFilter {
  FilterSettings _settings;

  LocationPoint? _lastAcceptedPoint;

  LocationFilter({FilterSettings settings = const FilterSettings()})
    : _settings = settings;

  /// The rules currently being applied.
  FilterSettings get settings => _settings;

  /// The most recent fix that joined the route, or null before the first.
  LocationPoint? get lastAcceptedPoint => _lastAcceptedPoint;

  /// Applies a different profile to subsequent fixes, keeping the route.
  ///
  /// Called when the user changes travel mode part-way through a journey —
  /// they get off a train and into a car — and deliberately does **not** reset
  /// [lastAcceptedPoint].
  ///
  /// Every use the anchor is put to is a mode-independent fact about where the
  /// user was: its timestamp orders the next fix, its coordinates measure the
  /// distance travelled, and its accuracy sizes the uncertainty the movement
  /// has to exceed. Its *speed* is never read — the implied-speed check uses
  /// the incoming fix's own reading — so there is no value carried across that
  /// the old profile could have coloured.
  ///
  /// Clearing it would be the unsafe choice, not the cautious one. An empty
  /// filter accepts its next fix unconditionally as the first point of a
  /// route, which would skip every plausibility check at exactly the moment
  /// the user steps onto a platform where GPS is at its worst, and would break
  /// the route where nothing about the journey was broken.
  void reconfigure(FilterSettings settings) {
    _settings = settings;
  }

  /// Processes a GPS fix.
  FilterResult process(LocationPoint point) {
    final assessment = LocationQualityRating.assess(point);

    FilterResult reject(FilterResultType type) => FilterResult(
      type: type,
      observation: point,
      assessment: assessment,
    );

    FilterResult accept() {
      _lastAcceptedPoint = point;
      return FilterResult(
        type: FilterResultType.accepted,
        observation: point,
        assessment: assessment,
      );
    }

    // --------------------------------------------------------
    // A fix with no usable position cannot join the route, and
    // cannot be trusted as a baseline for the next comparison.
    // --------------------------------------------------------
    if (!assessment.isUsable) {
      return reject(FilterResultType.poorAccuracy);
    }

    // --------------------------------------------------------
    // First point is always accepted.
    // --------------------------------------------------------
    if (_lastAcceptedPoint == null) return accept();

    final previous = _lastAcceptedPoint!;

    // --------------------------------------------------------
    // Horizontal accuracy filter.
    // --------------------------------------------------------
    if (point.accuracy > settings.maxAccuracy) {
      return reject(FilterResultType.poorAccuracy);
    }

    // --------------------------------------------------------
    // Timestamp filter.
    // Reject points older than the previous accepted point.
    // --------------------------------------------------------
    if (!point.timestamp.isAfter(previous.timestamp)) {
      return reject(FilterResultType.invalidTimestamp);
    }

    // --------------------------------------------------------
    // Speed filter.
    // --------------------------------------------------------
    if (point.speed > settings.maxSpeed) {
      return reject(FilterResultType.unrealisticSpeed);
    }

    // --------------------------------------------------------
    // Distance from previous point.
    // --------------------------------------------------------
    final distance = Geolocator.distanceBetween(
      previous.latitude,
      previous.longitude,
      point.latitude,
      point.longitude,
    );

    // --------------------------------------------------------
    // Duplicate point.
    // --------------------------------------------------------
    if (distance == 0) {
      return reject(FilterResultType.duplicate);
    }

    // --------------------------------------------------------
    // Ignore tiny GPS drift.
    // --------------------------------------------------------
    if (distance < settings.minMovementDistance) {
      return reject(FilterResultType.tooClose);
    }

    // --------------------------------------------------------
    // Minimum time between accepted points.
    // --------------------------------------------------------
    final elapsed = point.timestamp.difference(previous.timestamp);
    if (elapsed < settings.minTimeBetweenPoints) {
      return reject(FilterResultType.tooClose);
    }

    // --------------------------------------------------------
    // Movement has to be bigger than the doubt about it.
    //
    // Two fixes each accurate to 50 m can sit 70 m apart without the vehicle
    // having moved at all; drawing a line between them invents a journey. The
    // threshold scales with the accuracy of the fixes involved, so a clean
    // fix is unaffected and only a degrading sensor is held to a longer stride.
    // Rejecting here does not break the route: the previous accepted point
    // stays as the anchor, so a vehicle that really is moving covers the
    // distance over the next few fixes and rejoins with a straight line
    // instead of a zig-zag.
    // --------------------------------------------------------
    final uncertainty =
        settings.accuracyMovementFactor *
        (point.accuracy > previous.accuracy
            ? point.accuracy
            : previous.accuracy);

    if (distance < uncertainty) {
      return reject(FilterResultType.uncertainMovement);
    }

    // --------------------------------------------------------
    // Movement has to be physically possible.
    //
    // The reported-speed check above uses what the fix claims about itself;
    // this uses what it claims about where it is. A fix that reports 15 m/s
    // while landing 80 m from the last point one second ago is not travelling,
    // it is jumping, and that is the spike this exists to stop.
    // --------------------------------------------------------
    final seconds = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    final impliedSpeed = distance / seconds;

    if (impliedSpeed > settings.maxSpeed) {
      return reject(FilterResultType.implausibleJump);
    }

    if (assessment.hasUsableSpeed) {
      final allowed =
          point.speed * settings.impliedSpeedFactor + settings.impliedSpeedSlack;

      if (impliedSpeed > allowed) {
        return reject(FilterResultType.implausibleJump);
      }
    }

    return accept();
  }

  /// Clears the filter state.
  ///
  /// Call this whenever a new trip begins.
  void reset() {
    _lastAcceptedPoint = null;
  }
}
