import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/trip_analysis.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/utils/finite_value.dart';

/// Aggregates a vehicle's completed trips into lifetime statistics.
///
/// Single source of truth for vehicle-level numbers: [TripAnalyzer] delegates
/// here for the vehicle block on Trip Details, and the vehicle screens use it
/// directly, so the two can never drift.
///
/// Pure and synchronous, so it is testable without a database and never runs
/// inside a widget build.
class VehicleAnalyzer {
  const VehicleAnalyzer();

  /// Builds lifetime stats for [vehicle] from [trips].
  ///
  /// [tripDistance] is the distance of the trip currently in focus, used only
  /// for the per-trip fuel estimate; pass 0 when there is no focused trip.
  VehicleAnalysis analyze({
    required Vehicle vehicle,
    required List<Trip> trips,
    double tripDistance = 0,
  }) {
    var lifetimeDistance = 0.0;
    var longest = 0.0;
    var drivingSeconds = 0.0;

    // Records come from values the trips already stored, so nothing is
    // recomputed from route points here.
    double? topSpeed;
    double? highestElevation;

    for (final trip in trips) {
      final distance = FiniteValue.doubleValue(trip.totalDistance, min: 0);
      lifetimeDistance += distance;
      if (distance > longest) longest = distance;
      drivingSeconds += FiniteValue.doubleValue(trip.movingDuration, min: 0);

      final speed = trip.maxSpeed;
      if (speed != null && speed.isFinite && speed > 0) {
        if (topSpeed == null || speed > topSpeed) topSpeed = speed;
      }

      final elevation = trip.maxElevation;
      if (elevation != null && elevation.isFinite) {
        if (highestElevation == null || elevation > highestElevation) {
          highestElevation = elevation;
        }
      }
    }

    final tripLitres = estimateLitres(vehicle, tripDistance);
    final lifetimeLitres = estimateLitres(vehicle, lifetimeDistance);

    return VehicleAnalysis(
      vehicle: vehicle,
      tripCount: trips.length,
      lifetimeDistance: lifetimeDistance,
      lifetimeDrivingTime: Duration(seconds: drivingSeconds.round()),
      longestTripDistance: longest,
      lifetimeAverageSpeed: drivingSeconds > 0
          ? lifetimeDistance / drivingSeconds
          : 0,
      tripFuelLitres: tripLitres,
      lifetimeFuelLitres: lifetimeLitres,
      tripFuelCost: estimateCost(vehicle, tripLitres),
      lifetimeFuelCost: estimateCost(vehicle, lifetimeLitres),
      topSpeed: topSpeed,
      highestElevation: highestElevation,
    );
  }

  /// Litres for [metres], or null when the vehicle cannot support the estimate.
  ///
  /// Fuel is only ever inferred from what the user configured. Electric
  /// vehicles are excluded outright rather than reported in litres.
  static double? estimateLitres(Vehicle vehicle, double metres) {
    final economy = vehicle.fuelEconomy;

    if (economy == null || !economy.isFinite || economy <= 0) return null;
    if (vehicle.fuelType != null && !vehicle.fuelType!.usesLiquidFuel) {
      return null;
    }
    if (!metres.isFinite || metres < 0) return null;

    // economy is litres per 100 km.
    return (metres / 1000.0) * (economy / 100.0);
  }

  /// Cost for [litres], or null without a configured price.
  static double? estimateCost(Vehicle vehicle, double? litres) {
    if (litres == null) return null;

    final price = vehicle.fuelPricePerLitre;
    if (price == null || !price.isFinite || price <= 0) return null;

    return litres * price;
  }
}
