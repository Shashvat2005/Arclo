import 'dart:math' as math;

import 'package:car_tracker/core/location/route_segments.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/recorded_stop.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/trip_analysis.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/services/vehicle/vehicle_analyzer.dart';
import 'package:car_tracker/utils/finite_value.dart';
import 'package:latlong2/latlong.dart';

/// Turns a stored trip and its route into everything the Trip Details screen
/// displays.
///
/// Pure and synchronous so it can be unit tested without a database, and so the
/// UI can run it once and hold the result rather than recomputing per build.
class TripAnalyzer {
  const TripAnalyzer();

  /// Below this speed a point counts as stopped (m/s). Matches the threshold
  /// [TripStatisticsService] already uses so the two agree.
  static const double movingSpeedThreshold = 0.5;

  /// Fallback threshold for reconstructing stops on trips recorded before the
  /// app detected them live. Trips recorded since carry their own stops,
  /// found against whatever threshold the user had configured at the time.
  static const Duration minStopDuration = Duration(seconds: 20);

  /// Window (in samples) used to smooth altitude before any climb maths.
  static const int elevationSmoothingWindow = 5;

  /// Cumulative climb, in metres, that must accrue before it counts as ascent.
  /// Consumer GPS altitude drifts by several metres at rest; without this the
  /// "total ascent" of a parked car grows all day.
  static const double elevationNoiseThreshold = 3.0;

  /// A slope is only computed across at least this much horizontal distance.
  /// Two points a metre apart with 4m of altitude noise would otherwise read
  /// as a 400% grade.
  static const double minGradientDistance = 20.0;

  /// Grades beyond this are treated as GPS artefacts, not road.
  static const double maxPlausibleGradient = 30.0;

  static const double _earthRadius = 6371000.0;

  /// Builds the analysis. [route] may be empty or unsorted.
  TripAnalysis analyze({
    required Trip trip,
    required List<LocationPoint> route,
    Vehicle? vehicle,
    List<Trip> vehicleTrips = const [],
    List<RecordedStop> recordedStops = const [],
    Duration? stopThreshold,
    bool excludeRouteGaps = false,
    double? vehicleTripDistance,
  }) {
    final samples = _buildSamples(route, excludeRouteGaps: excludeRouteGaps);

    final analysis = TripAnalysis(
      trip: trip,
      samples: samples,
      pointCount: samples.length,
      totalDuration: _totalDuration(trip, samples),
      movingDuration: _movingDuration(trip, samples),
      stoppedDuration: _stoppedDuration(trip, samples),
      totalDistance: samples.isEmpty
          ? FiniteValue.doubleValue(trip.totalDistance, min: 0)
          : samples.last.cumulativeDistance,
      speed: _analyzeSpeed(trip, samples),
      elevation: _analyzeElevation(samples),
      gradient: _analyzeGradient(samples),
      stops: _analyzeStopsFor(trip, samples, recordedStops, stopThreshold),
      gps: _analyzeGpsQuality(samples),
    );

    if (vehicle == null) return analysis;

    return analysis.copyWithVehicle(
      _analyzeVehicle(
        vehicle: vehicle,
        trips: vehicleTrips,
        tripDistance: vehicleTripDistance ?? analysis.totalDistance,
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────
  // Samples
  // ───────────────────────────────────────────────────────────────

  /// Drops points with non-finite coordinates, sorts by time, and precomputes
  /// cumulative distance, elapsed time, and smoothed altitude.
  List<TripSample> _buildSamples(
    List<LocationPoint> route, {
    required bool excludeRouteGaps,
  }) {
    final usable =
        route
            .where(
              (p) =>
                  FiniteValue.isFiniteNumber(p.latitude) &&
                  FiniteValue.isFiniteNumber(p.longitude) &&
                  p.latitude.abs() <= 90 &&
                  p.longitude.abs() <= 180,
            )
            .toList()
          ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    if (usable.isEmpty) return const [];

    final altitudes = usable
        .map((p) => FiniteValue.doubleValue(p.altitude))
        .toList(growable: false);
    final smoothed = _movingAverage(altitudes, elevationSmoothingWindow);

    final first = usable.first;
    final samples = <TripSample>[];
    var cumulative = 0.0;

    for (var i = 0; i < usable.length; i++) {
      final point = usable[i];

      if (i > 0 &&
          (!excludeRouteGaps || !RouteGap.isGap(usable[i - 1], point))) {
        final step = _distanceBetween(usable[i - 1], point);
        if (step.isFinite) cumulative += step;
      }

      samples.add(
        TripSample(
          position: LatLng(point.latitude, point.longitude),
          timestamp: point.timestamp,
          elapsedSeconds:
              point.timestamp.difference(first.timestamp).inMilliseconds /
              1000.0,
          cumulativeDistance: cumulative,
          speed: FiniteValue.doubleValue(point.speed, min: 0),
          altitude: altitudes[i],
          smoothedAltitude: smoothed[i],
          accuracy: FiniteValue.doubleValue(point.accuracy, min: 0),
          verticalAccuracy: FiniteValue.isFiniteNumber(point.verticalAccuracy)
              ? point.verticalAccuracy
              : null,
        ),
      );
    }

    return samples;
  }

  List<double> _movingAverage(List<double> values, int window) {
    if (values.length < 3 || window < 2) return List<double>.from(values);

    final half = window ~/ 2;
    return List<double>.generate(values.length, (i) {
      final start = math.max(0, i - half);
      final end = math.min(values.length - 1, i + half);
      var sum = 0.0;
      for (var j = start; j <= end; j++) {
        sum += values[j];
      }
      return sum / (end - start + 1);
    }, growable: false);
  }

  // ───────────────────────────────────────────────────────────────
  // Durations
  // ───────────────────────────────────────────────────────────────

  /// The trip: from pressing start to pressing stop.
  ///
  /// Deliberately not the span of the stored points. Points are only stored
  /// once the GPS stream delivers them and only when the filter accepts them,
  /// so a span-based figure silently loses the seconds before the first fix
  /// and — much larger in practice — every minute spent stationary at the end
  /// of a drive, when the movement filter rejects everything.
  ///
  /// Falls back to the point span only when the trip has no usable start/end
  /// pair, e.g. a session that was never finished.
  Duration _totalDuration(Trip trip, List<TripSample> samples) {
    return _sessionDuration(trip) ?? _pointSpan(samples);
  }

  /// START to STOP, or null when the trip does not record both.
  Duration? _sessionDuration(Trip trip) {
    final start = trip.startTime;
    final end = trip.endTime;
    if (start == null || end == null || end.isBefore(start)) return null;
    return end.difference(start);
  }

  Duration _pointSpan(List<TripSample> samples) {
    if (samples.length < 2) return Duration.zero;
    return samples.last.timestamp.difference(samples.first.timestamp);
  }

  /// Time the vehicle was moving.
  ///
  /// Summed over the gaps between consecutive stored points, counting a gap as
  /// movement when the average of its two reported speeds clears the
  /// threshold. Capped at the trip's own length, so a GPS clock that runs
  /// ahead of the session cannot claim more movement than there was time for.
  Duration _movingDuration(Trip trip, List<TripSample> samples) {
    if (samples.isEmpty) {
      final total = _totalDuration(trip, samples).inMilliseconds;
      final saved = FiniteValue.doubleValue(trip.movingDuration, min: 0) * 1000;
      return Duration(milliseconds: math.min(saved, total).round());
    }
    if (samples.length < 2) return Duration.zero;

    var millis = 0;
    for (var i = 1; i < samples.length; i++) {
      final gap = samples[i].timestamp
          .difference(samples[i - 1].timestamp)
          .inMilliseconds;
      if (gap <= 0) continue;

      final mean = (samples[i - 1].speed + samples[i].speed) / 2;
      if (mean > movingSpeedThreshold) millis += gap;
    }

    final total = _totalDuration(trip, samples).inMilliseconds;
    return Duration(milliseconds: millis > total ? total : millis);
  }

  /// Everything in the trip that was not movement.
  ///
  /// Keeping this as the remainder is what preserves
  /// `moving + stopped == total`. Traffic, waiting and parking land here, and
  /// so do the intervals the user paused and any time the GPS could not speak
  /// for — before the first fix, during an outage — rather than disappearing
  /// from the trip altogether.
  Duration _stoppedDuration(Trip trip, List<TripSample> samples) {
    final stopped =
        _totalDuration(trip, samples) - _movingDuration(trip, samples);
    return stopped.isNegative ? Duration.zero : stopped;
  }

  // ───────────────────────────────────────────────────────────────
  // Speed
  // ───────────────────────────────────────────────────────────────

  SpeedAnalysis _analyzeSpeed(Trip trip, List<TripSample> samples) {
    if (samples.isEmpty) {
      return SpeedAnalysis(
        average: FiniteValue.doubleValue(trip.averageSpeed, min: 0),
        movingAverage: FiniteValue.doubleValue(trip.movingAverageSpeed, min: 0),
        max: FiniteValue.doubleValue(trip.maxSpeed, min: 0),
        median: 0,
        percentile85: 0,
      );
    }

    final distance = samples.last.cumulativeDistance;
    final total = _totalDuration(trip, samples).inMilliseconds / 1000.0;
    final moving = _movingDuration(trip, samples).inMilliseconds / 1000.0;

    final speeds = samples.map((s) => s.speed).toList()..sort();

    return SpeedAnalysis(
      average: total > 0 ? distance / total : 0,
      movingAverage: moving > 0 ? distance / moving : 0,
      max: speeds.isEmpty ? 0 : speeds.last,
      median: _percentile(speeds, 0.5),
      percentile85: _percentile(speeds, 0.85),
    );
  }

  /// [sorted] must be ascending. Linear interpolation between neighbours.
  double _percentile(List<double> sorted, double fraction) {
    if (sorted.isEmpty) return 0;
    if (sorted.length == 1) return sorted.first;

    final position = (sorted.length - 1) * fraction;
    final lower = position.floor();
    final upper = position.ceil();
    if (lower == upper) return sorted[lower];

    final weight = position - lower;
    return sorted[lower] * (1 - weight) + sorted[upper] * weight;
  }

  // ───────────────────────────────────────────────────────────────
  // Elevation
  // ───────────────────────────────────────────────────────────────

  ElevationAnalysis _analyzeElevation(List<TripSample> samples) {
    if (samples.isEmpty) return ElevationAnalysis.empty;

    final altitudes = samples.map((s) => s.altitude).toList();
    var min = altitudes.first;
    var max = altitudes.first;
    for (final a in altitudes) {
      if (a < min) min = a;
      if (a > max) max = a;
    }

    // Hysteresis over the smoothed series: only bank a climb once it has
    // exceeded the noise threshold, then start measuring the next one.
    var ascent = 0.0;
    var descent = 0.0;
    var anchor = samples.first.smoothedAltitude;

    for (var i = 1; i < samples.length; i++) {
      final current = samples[i].smoothedAltitude;
      final delta = current - anchor;

      if (delta >= elevationNoiseThreshold) {
        ascent += delta;
        anchor = current;
      } else if (delta <= -elevationNoiseThreshold) {
        descent += -delta;
        anchor = current;
      }
    }

    return ElevationAnalysis(
      start: samples.first.altitude,
      end: samples.last.altitude,
      min: min,
      max: max,
      ascent: ascent,
      descent: descent,
      isReliable: samples.length >= elevationSmoothingWindow,
    );
  }

  // ───────────────────────────────────────────────────────────────
  // Gradient
  // ───────────────────────────────────────────────────────────────

  GradientAnalysis _analyzeGradient(List<TripSample> samples) {
    if (samples.length < 2) return GradientAnalysis.empty;

    final grades = <double>[];

    // Walk forward accumulating distance until the segment is long enough to
    // support a slope, then measure across it.
    var anchorIndex = 0;
    for (var i = 1; i < samples.length; i++) {
      final run =
          samples[i].cumulativeDistance -
          samples[anchorIndex].cumulativeDistance;
      if (run < minGradientDistance) continue;

      final rise =
          samples[i].smoothedAltitude - samples[anchorIndex].smoothedAltitude;
      final grade = (rise / run) * 100;

      if (grade.isFinite && grade.abs() <= maxPlausibleGradient) {
        grades.add(grade);
      }
      anchorIndex = i;
    }

    if (grades.isEmpty) return GradientAnalysis.empty;

    final uphill = grades.where((g) => g > 0).toList();
    final downhill = grades.where((g) => g < 0).toList();

    return GradientAnalysis(
      maxUphill: uphill.isEmpty ? 0 : uphill.reduce(math.max),
      maxDownhill: downhill.isEmpty ? 0 : downhill.reduce(math.min),
      averageUphill: uphill.isEmpty ? 0 : _mean(uphill),
      averageDownhill: downhill.isEmpty ? 0 : _mean(downhill),
      isReliable: true,
    );
  }

  double _mean(List<double> values) =>
      values.isEmpty ? 0 : values.reduce((a, b) => a + b) / values.length;

  // ───────────────────────────────────────────────────────────────
  // Stops
  // ───────────────────────────────────────────────────────────────

  /// Prefers the stops the recorder actually observed.
  ///
  /// A trip recorded with stop detection carries an observation count, so an
  /// empty stop list on such a trip means "there were none" — quite different
  /// from an older trip, where it means "nobody was looking". Only the latter
  /// is reconstructed from the route.
  StopAnalysis _analyzeStopsFor(
    Trip trip,
    List<TripSample> samples,
    List<RecordedStop> recordedStops,
    Duration? stopThreshold,
  ) {
    final threshold = stopThreshold ?? minStopDuration;
    final wasDetecting = trip.observedPointCount != null;

    if (recordedStops.isNotEmpty || wasDetecting) {
      final stops = recordedStops.map(TripStop.fromRecorded).toList();
      return StopAnalysis(
        stops: stops,
        totalStopped: stops.fold(
          Duration.zero,
          (sum, stop) => sum + stop.duration,
        ),
        source: stops.isEmpty ? StopSource.none : StopSource.recorded,
        threshold: threshold,
      );
    }

    return _deriveStops(samples, threshold);
  }

  /// Reconstructs stops from a stored route, for trips that predate live
  /// detection. Coarser by nature: it can only see the points the filter kept,
  /// and knows nothing about the quality of the fixes in between.
  StopAnalysis _deriveStops(List<TripSample> samples, Duration threshold) {
    if (samples.length < 2) {
      return StopAnalysis(
        stops: const [],
        totalStopped: Duration.zero,
        source: StopSource.derived,
        threshold: threshold,
      );
    }

    final stops = <TripStop>[];
    TripSample? stopStart;

    void closeStop(TripSample end) {
      final start = stopStart;
      if (start == null) return;
      final duration = end.timestamp.difference(start.timestamp);
      if (duration >= threshold) {
        stops.add(
          TripStop(
            start: start.timestamp,
            end: end.timestamp,
            position: start.position,
          ),
        );
      }
      stopStart = null;
    }

    for (final sample in samples) {
      final stationary = sample.speed <= movingSpeedThreshold;
      if (stationary) {
        stopStart ??= sample;
      } else {
        closeStop(sample);
      }
    }
    closeStop(samples.last);

    final total = stops.fold<Duration>(
      Duration.zero,
      (sum, stop) => sum + stop.duration,
    );

    return StopAnalysis(
      stops: stops,
      totalStopped: total,
      source: StopSource.derived,
      threshold: threshold,
    );
  }

  // ───────────────────────────────────────────────────────────────
  // GPS quality
  // ───────────────────────────────────────────────────────────────

  GpsQualityAnalysis _analyzeGpsQuality(List<TripSample> samples) {
    if (samples.isEmpty) return GpsQualityAnalysis.empty;

    var sum = 0.0;
    var best = double.infinity;
    var worst = 0.0;

    var verticalSum = 0.0;
    var verticalCount = 0;

    for (final sample in samples) {
      final accuracy = sample.accuracy;
      sum += accuracy;
      if (accuracy < best) best = accuracy;
      if (accuracy > worst) worst = accuracy;

      final vertical = sample.verticalAccuracy;
      if (vertical != null) {
        verticalSum += vertical;
        verticalCount++;
      }
    }

    return GpsQualityAnalysis(
      storedPoints: samples.length,
      averageAccuracy: sum / samples.length,
      bestAccuracy: best.isFinite ? best : 0,
      worstAccuracy: worst,
      averageVerticalAccuracy: verticalCount == 0
          ? null
          : verticalSum / verticalCount,
      pointsWithVerticalAccuracy: verticalCount,
    );
  }

  // ───────────────────────────────────────────────────────────────
  // Vehicle
  // ───────────────────────────────────────────────────────────────

  /// Delegates to [VehicleAnalyzer] so vehicle numbers have one implementation
  /// shared with the vehicle screens.
  VehicleAnalysis _analyzeVehicle({
    required Vehicle vehicle,
    required List<Trip> trips,
    required double tripDistance,
  }) {
    return const VehicleAnalyzer().analyze(
      vehicle: vehicle,
      trips: trips,
      tripDistance: tripDistance,
    );
  }

  // ───────────────────────────────────────────────────────────────
  // Geometry
  // ───────────────────────────────────────────────────────────────

  double _distanceBetween(LocationPoint a, LocationPoint b) {
    final lat1 = _toRadians(a.latitude);
    final lat2 = _toRadians(b.latitude);
    final deltaLat = _toRadians(b.latitude - a.latitude);
    final deltaLon = _toRadians(b.longitude - a.longitude);

    final sinLat = math.sin(deltaLat / 2);
    final sinLon = math.sin(deltaLon / 2);
    final h =
        sinLat * sinLat + math.cos(lat1) * math.cos(lat2) * sinLon * sinLon;

    return _earthRadius * 2 * math.atan2(math.sqrt(h), math.sqrt(1 - h));
  }

  double _toRadians(double degrees) => degrees * math.pi / 180;
}
