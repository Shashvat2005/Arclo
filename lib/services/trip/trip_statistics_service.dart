import 'dart:math';
import 'package:car_tracker/core/location/route_segments.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/trip_statistics.dart';

class TripStatisticsService {
  static const double _speedThreshold = 0.5;
  static const double _earthRadius = 6371000.0;

  TripStatistics calculate(
    List<LocationPoint> points, {
    bool excludeGaps = false,
  }) {
    if (points.isEmpty) {
      return TripStatistics(
        totalDistance: 0,
        totalDuration: 0,
        movingDuration: 0,
        stopDuration: 0,
        averageSpeed: 0,
        movingAverageSpeed: 0,
        maxSpeed: 0,
        maxElevation: 0,
        minElevation: 0,
        pointCount: 0,
      );
    }

    final sortedPoints = List<LocationPoint>.from(points)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final totalDuration = sortedPoints.last.timestamp
        .difference(sortedPoints.first.timestamp)
        .inSeconds
        .toDouble();

    double totalDistance = 0;
    double movingDuration = 0;
    double maxSpeed = 0;
    double maxElevation = sortedPoints.first.altitude;
    double minElevation = sortedPoints.first.altitude;

    for (int i = 1; i < sortedPoints.length; i++) {
      final prev = sortedPoints[i - 1];
      final curr = sortedPoints[i];

      final gap = excludeGaps && RouteGap.isGap(prev, curr);
      if (!gap) totalDistance += distanceBetween(prev, curr);

      final elapsed = curr.timestamp.difference(prev.timestamp);
      final timeDiff = excludeGaps
          ? elapsed.inMilliseconds / 1000
          : elapsed.inSeconds.toDouble();
      final avgSpeed = (prev.speed + curr.speed) / 2;

      if (!gap && avgSpeed > _speedThreshold) {
        movingDuration += timeDiff;
      }

      maxSpeed = max(maxSpeed, max(prev.speed, curr.speed));
      maxElevation = max(maxElevation, max(prev.altitude, curr.altitude));
      minElevation = min(minElevation, min(prev.altitude, curr.altitude));
    }

    final stopDuration = totalDuration - movingDuration;
    final averageSpeed = totalDuration > 0
        ? totalDistance / totalDuration
        : 0.0;
    final movingAverageSpeed = movingDuration > 0
        ? totalDistance / movingDuration
        : 0.0;

    return TripStatistics(
      totalDistance: totalDistance,
      totalDuration: totalDuration,
      movingDuration: movingDuration,
      stopDuration: stopDuration,
      averageSpeed: averageSpeed,
      movingAverageSpeed: movingAverageSpeed,
      maxSpeed: maxSpeed,
      maxElevation: maxElevation,
      minElevation: minElevation,
      pointCount: sortedPoints.length,
    );
  }

  static double distanceBetween(LocationPoint a, LocationPoint b) {
    final lat1 = _toRadians(a.latitude);
    final lat2 = _toRadians(b.latitude);
    final deltaLat = _toRadians(b.latitude - a.latitude);
    final deltaLon = _toRadians(b.longitude - a.longitude);

    final sinDeltaLat = sin(deltaLat / 2);
    final sinDeltaLon = sin(deltaLon / 2);
    final aVal =
        sinDeltaLat * sinDeltaLat +
        cos(lat1) * cos(lat2) * sinDeltaLon * sinDeltaLon;
    final c = 2 * atan2(sqrt(aVal), sqrt(1 - aVal));

    return _earthRadius * c;
  }

  static double _toRadians(double degrees) => degrees * pi / 180;
}
