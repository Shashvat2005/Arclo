import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:latlong2/latlong.dart';

/// Where a displayed number came from. Surfaced in the UI so an inferred value
/// is never mistaken for something the app actually measured.
enum MetricSource {
  /// Written to the database by the recording pipeline.
  recorded,

  /// Derived deterministically from recorded data.
  calculated,

  /// Inferred from user-configured vehicle settings.
  estimated,
}

/// One resampled point along the trip, carrying the cumulative values the
/// charts need so they never recompute during paint.
class TripSample {
  const TripSample({
    required this.position,
    required this.timestamp,
    required this.elapsedSeconds,
    required this.cumulativeDistance,
    required this.speed,
    required this.altitude,
    required this.smoothedAltitude,
    required this.accuracy,
    this.verticalAccuracy,
  });

  final LatLng position;
  final DateTime timestamp;

  /// Seconds since the first point.
  final double elapsedSeconds;

  /// Metres travelled since the first point.
  final double cumulativeDistance;

  /// Metres per second.
  final double speed;

  final double altitude;

  /// Altitude after noise smoothing; used for ascent/descent and gradient.
  final double smoothedAltitude;

  final double accuracy;
  final double? verticalAccuracy;
}

class SpeedAnalysis {
  const SpeedAnalysis({
    required this.average,
    required this.movingAverage,
    required this.max,
    required this.median,
    required this.percentile85,
  });

  /// All values in metres per second.
  final double average;
  final double movingAverage;
  final double max;
  final double median;
  final double percentile85;

  static const empty = SpeedAnalysis(
    average: 0,
    movingAverage: 0,
    max: 0,
    median: 0,
    percentile85: 0,
  );
}

class ElevationAnalysis {
  const ElevationAnalysis({
    required this.start,
    required this.end,
    required this.min,
    required this.max,
    required this.ascent,
    required this.descent,
    required this.isReliable,
  });

  /// All values in metres.
  final double start;
  final double end;
  final double min;
  final double max;

  /// Cumulative climb/drop after noise filtering.
  final double ascent;
  final double descent;

  /// False when the trip has too few points, or vertical accuracy is so poor
  /// that climb totals would be meaningless.
  final bool isReliable;

  double get net => end - start;

  static const empty = ElevationAnalysis(
    start: 0,
    end: 0,
    min: 0,
    max: 0,
    ascent: 0,
    descent: 0,
    isReliable: false,
  );
}

class GradientAnalysis {
  const GradientAnalysis({
    required this.maxUphill,
    required this.maxDownhill,
    required this.averageUphill,
    required this.averageDownhill,
    required this.isReliable,
  });

  /// Percent grade. Uphill values are positive, downhill negative.
  final double maxUphill;
  final double maxDownhill;
  final double averageUphill;
  final double averageDownhill;

  /// False when no segment was long enough to yield a trustworthy slope.
  final bool isReliable;

  static const empty = GradientAnalysis(
    maxUphill: 0,
    maxDownhill: 0,
    averageUphill: 0,
    averageDownhill: 0,
    isReliable: false,
  );
}

class TripStop {
  const TripStop({
    required this.start,
    required this.end,
    required this.position,
  });

  final DateTime start;
  final DateTime end;
  final LatLng position;

  Duration get duration => end.difference(start);
}

class StopAnalysis {
  const StopAnalysis({required this.stops, required this.totalStopped});

  final List<TripStop> stops;
  final Duration totalStopped;

  int get count => stops.length;

  Duration get longest => stops.isEmpty
      ? Duration.zero
      : stops
            .map((s) => s.duration)
            .reduce((a, b) => a >= b ? a : b);

  static const empty = StopAnalysis(stops: [], totalStopped: Duration.zero);
}

/// GPS quality for the points that were stored.
///
/// The recording pipeline only persists points the [LocationFilter] accepted,
/// so rejected counts and retention are not recoverable after the fact. Those
/// fields are intentionally absent rather than guessed.
class GpsQualityAnalysis {
  const GpsQualityAnalysis({
    required this.storedPoints,
    required this.averageAccuracy,
    required this.bestAccuracy,
    required this.worstAccuracy,
    required this.averageVerticalAccuracy,
    required this.pointsWithVerticalAccuracy,
  });

  /// Points persisted for this trip. Every stored point passed the filter.
  final int storedPoints;

  /// Horizontal accuracy in metres. Lower is better.
  final double averageAccuracy;
  final double bestAccuracy;
  final double worstAccuracy;

  /// Null when no stored point reported vertical accuracy.
  final double? averageVerticalAccuracy;
  final int pointsWithVerticalAccuracy;

  static const empty = GpsQualityAnalysis(
    storedPoints: 0,
    averageAccuracy: 0,
    bestAccuracy: 0,
    worstAccuracy: 0,
    averageVerticalAccuracy: null,
    pointsWithVerticalAccuracy: 0,
  );
}

/// Lifetime totals for the trip's vehicle, plus fuel figures when the vehicle
/// has been configured with an economy value.
class VehicleAnalysis {
  const VehicleAnalysis({
    required this.vehicle,
    required this.tripCount,
    required this.lifetimeDistance,
    required this.lifetimeDrivingTime,
    required this.longestTripDistance,
    required this.lifetimeAverageSpeed,
    required this.tripFuelLitres,
    required this.lifetimeFuelLitres,
    required this.tripFuelCost,
    required this.lifetimeFuelCost,
    this.topSpeed,
    this.highestElevation,
  });

  final Vehicle vehicle;
  final int tripCount;

  /// Metres across every trip for this vehicle.
  final double lifetimeDistance;
  final Duration lifetimeDrivingTime;
  final double longestTripDistance;

  /// Metres per second.
  final double lifetimeAverageSpeed;

  /// Null when the vehicle has no configured fuel economy.
  final double? tripFuelLitres;
  final double? lifetimeFuelLitres;

  /// Null when the vehicle has no configured fuel price.
  final double? tripFuelCost;
  final double? lifetimeFuelCost;

  /// Fastest speed across all this vehicle's trips, m/s. Null when no trip
  /// recorded one.
  final double? topSpeed;

  /// Highest elevation across all this vehicle's trips, metres. Null when no
  /// trip recorded one.
  final double? highestElevation;

  /// True once at least one trip has been recorded for this vehicle.
  bool get hasTrips => tripCount > 0;

  double get averageTripDistance =>
      tripCount == 0 ? 0 : lifetimeDistance / tripCount;

  bool get hasFuelEconomy => tripFuelLitres != null;
  bool get hasFuelCost => tripFuelCost != null;
}

/// Everything the Trip Details screen renders, computed once off the UI thread
/// of the build method and passed down immutably.
class TripAnalysis {
  const TripAnalysis({
    required this.trip,
    required this.samples,
    required this.pointCount,
    required this.elapsedDuration,
    required this.recordingDuration,
    required this.movingDuration,
    required this.stoppedDuration,
    required this.totalDistance,
    required this.speed,
    required this.elevation,
    required this.gradient,
    required this.stops,
    required this.gps,
    this.vehicle,
  });

  final Trip trip;

  /// Chronological samples. Empty when the trip has no stored route.
  final List<TripSample> samples;

  final int pointCount;

  /// Wall-clock span between the trip's recorded start and end times.
  final Duration elapsedDuration;

  /// Span actually covered by stored points, which can be shorter than
  /// [elapsedDuration] if recording paused.
  final Duration recordingDuration;

  final Duration movingDuration;
  final Duration stoppedDuration;

  /// Metres, recomputed from the route rather than trusting the stored total.
  final double totalDistance;

  final SpeedAnalysis speed;
  final ElevationAnalysis elevation;
  final GradientAnalysis gradient;
  final StopAnalysis stops;
  final GpsQualityAnalysis gps;

  /// Null when the trip's vehicle no longer exists.
  final VehicleAnalysis? vehicle;

  bool get hasRoute => samples.length >= 2;

  /// True when the route has enough spread to draw a meaningful chart.
  bool get hasChartableData => samples.length >= 3;

  TripAnalysis copyWithVehicle(VehicleAnalysis? value) => TripAnalysis(
    trip: trip,
    samples: samples,
    pointCount: pointCount,
    elapsedDuration: elapsedDuration,
    recordingDuration: recordingDuration,
    movingDuration: movingDuration,
    stoppedDuration: stoppedDuration,
    totalDistance: totalDistance,
    speed: speed,
    elevation: elevation,
    gradient: gradient,
    stops: stops,
    gps: gps,
    vehicle: value,
  );
}
