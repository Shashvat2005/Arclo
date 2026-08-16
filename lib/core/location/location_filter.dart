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

  const FilterSettings({
    this.maxAccuracy = 20.0,
    this.minMovementDistance = 5.0,
    this.maxSpeed = 70.0,
    this.minTimeBetweenPoints = const Duration(milliseconds: 500),
  });

  FilterSettings copyWith({
    double? maxAccuracy,
    double? minMovementDistance,
    double? maxSpeed,
    Duration? minTimeBetweenPoints,
  }) {
    return FilterSettings(
      maxAccuracy: maxAccuracy ?? this.maxAccuracy,
      minMovementDistance: minMovementDistance ?? this.minMovementDistance,
      maxSpeed: maxSpeed ?? this.maxSpeed,
      minTimeBetweenPoints: minTimeBetweenPoints ?? this.minTimeBetweenPoints,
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
  final FilterSettings settings;

  LocationPoint? _lastAcceptedPoint;

  LocationFilter({this.settings = const FilterSettings()});

  /// The most recent fix that joined the route, or null before the first.
  LocationPoint? get lastAcceptedPoint => _lastAcceptedPoint;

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
    if (point.timestamp.difference(previous.timestamp) <
        settings.minTimeBetweenPoints) {
      return reject(FilterResultType.tooClose);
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
