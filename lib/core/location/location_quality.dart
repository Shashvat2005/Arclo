import 'package:car_tracker/models/location_point.dart';

/// How much a single GPS fix can be trusted.
///
/// Graded on the horizontal accuracy Core Location reports, which Apple
/// defines as the radius of uncertainty around the coordinate — a 20 m
/// accuracy means the true position is somewhere within 20 m, not that the
/// error is 20 m. Nothing here infers satellite counts or constellations: the
/// platform does not expose them, so the app does not claim them.
enum LocationQuality {
  /// Within a few metres. Lane-level.
  excellent,

  /// Good enough to trust the road you are on.
  good,

  /// Usable for a route, too coarse to trust a precise position.
  fair,

  /// Real but unreliable — an urban canyon or a cold start.
  poor,

  /// Core Location could not fix the position at all.
  invalid;

  /// Whether a fix carries any usable position information.
  bool get isUsable => this != LocationQuality.invalid;

  /// Whether a fix is trustworthy enough to make a decision from, as opposed
  /// to merely plotting. Stop detection uses this.
  bool get isDependable =>
      this == LocationQuality.excellent ||
      this == LocationQuality.good ||
      this == LocationQuality.fair;

  String get label => switch (this) {
    LocationQuality.excellent => 'Excellent',
    LocationQuality.good => 'Good',
    LocationQuality.fair => 'Fair',
    LocationQuality.poor => 'Poor',
    LocationQuality.invalid => 'Invalid',
  };
}

/// Everything the app can honestly say about one fix.
///
/// Speed and course are graded separately from position: Core Location can
/// return a solid coordinate with a meaningless course while stationary, and
/// marks both as unavailable with a negative value rather than null.
class LocationAssessment {
  const LocationAssessment({
    required this.quality,
    required this.hasUsableSpeed,
    required this.hasUsableCourse,
  });

  final LocationQuality quality;

  /// The reported speed is present and non-negative. When false the app must
  /// not conclude the vehicle is stationary from it.
  final bool hasUsableSpeed;

  /// The reported course is present and non-negative. Core Location reports a
  /// negative course when it cannot determine a direction, which is normal at
  /// a standstill.
  final bool hasUsableCourse;

  bool get isUsable => quality.isUsable;
}

/// Grades fixes. Pure, so the thresholds are testable and stated in one place.
abstract final class LocationQualityRating {
  /// Accuracy boundaries in metres, each the upper bound of its grade.
  static const double excellentAccuracy = 5;
  static const double goodAccuracy = 12;
  static const double fairAccuracy = 30;
  static const double poorAccuracy = 100;

  /// Beyond this the fix says almost nothing about where the car is.
  static const double unusableAccuracy = 500;

  static LocationQuality qualityOf(double horizontalAccuracy) {
    // Apple returns a negative accuracy when the position is invalid.
    if (!horizontalAccuracy.isFinite || horizontalAccuracy < 0) {
      return LocationQuality.invalid;
    }
    if (horizontalAccuracy <= excellentAccuracy) return LocationQuality.excellent;
    if (horizontalAccuracy <= goodAccuracy) return LocationQuality.good;
    if (horizontalAccuracy <= fairAccuracy) return LocationQuality.fair;
    if (horizontalAccuracy <= unusableAccuracy) return LocationQuality.poor;
    return LocationQuality.invalid;
  }

  static LocationAssessment assess(LocationPoint point) {
    final coordinatesValid =
        point.latitude.isFinite &&
        point.longitude.isFinite &&
        point.latitude.abs() <= 90 &&
        point.longitude.abs() <= 180;

    return LocationAssessment(
      quality: coordinatesValid
          ? qualityOf(point.accuracy)
          : LocationQuality.invalid,
      hasUsableSpeed: point.speed.isFinite && point.speed >= 0,
      // Bearing is Core Location's course. Negative means "unknown".
      hasUsableCourse:
          point.bearing.isFinite && point.bearing >= 0 && point.bearing < 360,
    );
  }
}
