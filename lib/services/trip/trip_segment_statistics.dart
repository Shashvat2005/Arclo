import 'dart:math';

import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/trip_segment.dart';

/// What one travel-mode segment covered.
class SegmentSummary {
  const SegmentSummary({
    required this.segment,
    required this.distance,
    required this.duration,
    required this.pointCount,
  });

  final TripSegment segment;

  /// Metres travelled while this mode was active.
  final double distance;

  /// How long it was active. Wall-clock, from the segment's own boundaries.
  final Duration duration;

  /// Route points that fell inside it.
  final int pointCount;
}

/// Attributes a trip's route to the travel modes it was recorded under.
///
/// Nothing is stored per segment: the route belongs to the trip, and this
/// divides the trip's own points by the segment boundaries the user created.
/// Computed on read, so a segment's figures can never disagree with the route
/// they came from.
///
/// Each **leg** between two consecutive points is credited to the segment its
/// later endpoint falls in. That is what makes the segment distances sum to
/// exactly the trip's total: crediting only legs wholly inside a segment would
/// silently drop the one that spans each boundary, and a details page whose
/// parts do not add up to its own headline is worse than no breakdown at all.
abstract final class TripSegmentStatistics {
  static const double _earthRadius = 6371000.0;

  static List<SegmentSummary> summarise({
    required List<TripSegment> segments,
    required List<LocationPoint> route,
  }) {
    if (segments.isEmpty) return const [];

    final sorted = List<TripSegment>.from(segments)
      ..sort((a, b) => a.startTime.compareTo(b.startTime));

    final points = List<LocationPoint>.from(route)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final distances = List<double>.filled(sorted.length, 0);
    final counts = List<int>.filled(sorted.length, 0);

    for (var i = 0; i < points.length; i++) {
      final index = _segmentIndexFor(sorted, points[i].timestamp);

      counts[index]++;
      if (i == 0) continue;

      distances[index] += _metresBetween(points[i - 1], points[i]);
    }

    return [
      for (var i = 0; i < sorted.length; i++)
        SegmentSummary(
          segment: sorted[i],
          distance: distances[i],
          duration: _durationOf(sorted[i], points),
          pointCount: counts[i],
        ),
    ];
  }

  /// Which segment a moment belongs to.
  ///
  /// The last segment that had already begun *strictly before* it — so a
  /// boundary instant belongs to the segment that is closing, not the one
  /// opening.
  ///
  /// That is not a tie-break flipped at random. A mode change is stamped from
  /// the most recent fix the recorder saw, so a boundary timestamp is almost
  /// always a real route point's timestamp — and that fix was observed while
  /// the *old* mode was still in force. Giving it to the new segment would
  /// hand the whole leg leading up to the change to the mode the user had not
  /// started yet: on a real journey, the walk to the station would be credited
  /// to the train.
  ///
  /// A point at or before the first segment's start belongs to that first
  /// segment. There is no route recorded before a journey's first mode — the
  /// trip and its first segment open together — so treating it as unclaimed
  /// would lose the opening fix.
  static int _segmentIndexFor(List<TripSegment> sorted, DateTime at) {
    for (var i = sorted.length - 1; i >= 0; i--) {
      if (sorted[i].startTime.isBefore(at)) return i;
    }
    return 0;
  }

  /// How long the segment ran.
  ///
  /// Its own boundaries where it has both. An open segment — the one in
  /// progress, or one a killed process left behind — is measured to the last
  /// point recorded inside it rather than to now, so a details page shows what
  /// was recorded rather than how long ago it happened.
  static Duration _durationOf(TripSegment segment, List<LocationPoint> points) {
    final end = segment.endTime;
    if (end != null) {
      return end.isAfter(segment.startTime)
          ? end.difference(segment.startTime)
          : Duration.zero;
    }

    DateTime? last;
    for (final point in points) {
      if (point.timestamp.isBefore(segment.startTime)) continue;
      last = point.timestamp;
    }

    return last == null ? Duration.zero : last.difference(segment.startTime);
  }

  /// Haversine, matching [TripStatisticsService] exactly so a segment's
  /// distance is measured the same way as the trip's.
  static double _metresBetween(LocationPoint a, LocationPoint b) {
    final lat1 = _toRadians(a.latitude);
    final lat2 = _toRadians(b.latitude);
    final deltaLat = _toRadians(b.latitude - a.latitude);
    final deltaLon = _toRadians(b.longitude - a.longitude);

    final sinDeltaLat = sin(deltaLat / 2);
    final sinDeltaLon = sin(deltaLon / 2);
    final aVal =
        sinDeltaLat * sinDeltaLat +
        cos(lat1) * cos(lat2) * sinDeltaLon * sinDeltaLon;

    return _earthRadius * 2 * atan2(sqrt(aVal), sqrt(1 - aVal));
  }

  static double _toRadians(double degrees) => degrees * pi / 180;
}
