import 'dart:math' as math;

import 'package:car_tracker/core/location/route_segments.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/trip_leg.dart';
import 'package:car_tracker/services/trip/trip_statistics_service.dart';

class TripLegStatistics {
  TripLegStatistics(this.leg);

  final TripLeg leg;
  double distance = 0;
  double movingSeconds = 0;
  double maxSpeed = 0;
  double? maxElevation;

  Duration get elapsed => (leg.end ?? leg.start).difference(leg.start);

  /// Allocate measured movement by elapsed time when one interval straddles
  /// a boundary. Missing portions of the route contribute no distance.
  static List<TripLegStatistics> calculate(
    List<TripLeg> legs,
    List<LocationPoint> route,
  ) {
    final stats = legs.map(TripLegStatistics.new).toList();
    if (stats.isEmpty) return stats;
    final points = route.onRoute.toList()
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    var index = 0;
    LocationPoint? previous;
    for (final point in points) {
      final at = point.timestamp.millisecondsSinceEpoch;
      final from = previous;
      previous = point;
      if (from != null && !RouteGap.isGap(from, point)) {
        final since = from.timestamp.millisecondsSinceEpoch;
        final interval = at - since;
        if (interval > 0) {
          final distance = TripStatisticsService.distanceBetween(from, point);
          final moving = (from.speed + point.speed) / 2 > 0.5;
          for (var i = index; i < legs.length; i++) {
            final start = legs[i].start.millisecondsSinceEpoch;
            if (start >= at) break;
            final end = legs[i].end?.millisecondsSinceEpoch ?? at;
            final overlap = math.min(end, at) - math.max(start, since);
            if (overlap <= 0) continue;
            stats[i].distance += distance * overlap / interval;
            if (moving) stats[i].movingSeconds += overlap / 1000;
          }
        }
      }
      while (index + 1 < legs.length &&
          !point.timestamp.isBefore(legs[index + 1].start)) {
        index++;
      }
      final stat = stats[index];
      if (point.timestamp.isBefore(stat.leg.start) ||
          (stat.leg.end?.isBefore(point.timestamp) ?? false)) {
        continue;
      }
      if (point.speed.isFinite) {
        stat.maxSpeed = math.max(stat.maxSpeed, point.speed);
      }
      if (point.altitude.isFinite) {
        stat.maxElevation = math.max(
          stat.maxElevation ?? point.altitude,
          point.altitude,
        );
      }
    }
    return stats;
  }
}
