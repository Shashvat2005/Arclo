import 'package:car_tracker/models/location_point.dart';
import 'package:geolocator/geolocator.dart';

/// Result of processing a location point.
enum FilterResultType {
  accepted,
  poorAccuracy,
  duplicate,
  tooClose,
  invalidTimestamp,
  unrealisticSpeed,
}

/// Result returned after filtering a location point.
class FilterResult {
  final FilterResultType type;
  final LocationPoint? point;

  const FilterResult({
    required this.type,
    this.point,
  });

  bool get accepted => type == FilterResultType.accepted;

  factory FilterResult.accepted(LocationPoint point) {
    return FilterResult(
      type: FilterResultType.accepted,
      point: point,
    );
  }

  factory FilterResult.rejected(FilterResultType type) {
    return FilterResult(type: type);
  }
}

/// Configuration used by the location filter.
class FilterSettings {
  /// Maximum allowed horizontal accuracy (meters).
  final double maxAccuracy;

  /// Minimum movement required before accepting a point (meters).
  final double minMovementDistance;

  /// Maximum allowed speed (m/s).
  final double maxSpeed;

  /// Minimum time between accepted points.
  final Duration minTimeBetweenPoints;

  const FilterSettings({
    this.maxAccuracy = 20.0,
    this.minMovementDistance = 5.0,
    this.maxSpeed = 70.0,
    this.minTimeBetweenPoints = const Duration(milliseconds: 500),
  });
}

/// Filters noisy GPS data before it reaches the tracking engine.
class LocationFilter {
  final FilterSettings settings;

  LocationPoint? _lastAcceptedPoint;

  LocationFilter({
    this.settings = const FilterSettings(),
  });

  /// Processes a GPS point.
  ///
  /// Returns a [FilterResult] indicating whether the point
  /// should be accepted or rejected.
  FilterResult process(LocationPoint point) {
    // --------------------------------------------------------
    // First point is always accepted.
    // --------------------------------------------------------
    if (_lastAcceptedPoint == null) {
      _lastAcceptedPoint = point;
      return FilterResult.accepted(point);
    }

    final previous = _lastAcceptedPoint!;

    // --------------------------------------------------------
    // Horizontal accuracy filter.
    // --------------------------------------------------------
    if (point.accuracy > settings.maxAccuracy) {
      return FilterResult.rejected(
        FilterResultType.poorAccuracy,
      );
    }

    // --------------------------------------------------------
    // Timestamp filter.
    // Reject points older than the previous accepted point.
    // --------------------------------------------------------
    if (!point.timestamp.isAfter(previous.timestamp)) {
      return FilterResult.rejected(
        FilterResultType.invalidTimestamp,
      );
    }

    // --------------------------------------------------------
    // Speed filter.
    // --------------------------------------------------------
    if (point.speed > settings.maxSpeed) {
      return FilterResult.rejected(
        FilterResultType.unrealisticSpeed,
      );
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
      return FilterResult.rejected(
        FilterResultType.duplicate,
      );
    }

    // --------------------------------------------------------
    // Ignore tiny GPS drift.
    // --------------------------------------------------------
    if (distance < settings.minMovementDistance) {
      return FilterResult.rejected(
        FilterResultType.tooClose,
      );
    }

    // --------------------------------------------------------
    // Minimum time between accepted points.
    // --------------------------------------------------------
    if (point.timestamp
            .difference(previous.timestamp) <
        settings.minTimeBetweenPoints) {
      return FilterResult.rejected(
        FilterResultType.tooClose,
      );
    }

    // --------------------------------------------------------
    // Accept point.
    // --------------------------------------------------------
    _lastAcceptedPoint = point;

    return FilterResult.accepted(point);
  }

  /// Clears the filter state.
  ///
  /// Call this whenever a new trip begins.
  void reset() {
    _lastAcceptedPoint = null;
  }
}