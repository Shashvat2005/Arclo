import 'package:car_tracker/database/dao/fuel_dao.dart';
import 'package:car_tracker/database/dao/vehicle_dao.dart';
import 'package:car_tracker/models/fuel_entry.dart';
import 'package:car_tracker/models/odometer_reading.dart';
import 'package:car_tracker/repository/fuel_repository.dart';
import 'package:car_tracker/repository/vehicle_repository.dart';

/// Why a fuel or odometer entry was rejected.
///
/// Returned rather than thrown so the UI can show a specific message without
/// parsing exception text.
enum FuelValidationError {
  litresNotPositive,
  odometerNegative,
  priceNegative,
  totalCostNegative,
  odometerBelowCurrent,
  invalidDate,
  unknownVehicle;

  String get message => switch (this) {
    FuelValidationError.litresNotPositive => 'Enter how many litres you added.',
    FuelValidationError.odometerNegative => 'Odometer cannot be negative.',
    FuelValidationError.priceNegative => 'Price per litre cannot be negative.',
    FuelValidationError.totalCostNegative => 'Total cost cannot be negative.',
    FuelValidationError.odometerBelowCurrent =>
      'Odometer is lower than this vehicle\'s current reading.',
    FuelValidationError.invalidDate => 'Choose a valid date and time.',
    FuelValidationError.unknownVehicle => 'This vehicle no longer exists.',
  };
}

/// Outcome of a save attempt.
class FuelSaveResult {
  const FuelSaveResult._({this.entryId, this.error});

  const FuelSaveResult.success(int id) : this._(entryId: id);
  const FuelSaveResult.failure(FuelValidationError error)
    : this._(error: error);

  final int? entryId;
  final FuelValidationError? error;

  bool get isSuccess => error == null;
}

/// Recording refuelling events and odometer history.
///
/// Kept separate from [VehicleService], which owns the vehicle profile: this
/// service owns the two append-only logs and the rules that guard them. All
/// validation lives here, never in widgets.
class FuelService {
  FuelService._();

  static final FuelService instance = FuelService._();

  final FuelRepository _fuel = FuelRepository(FuelDao());
  final VehicleRepository _vehicles = VehicleRepository(VehicleDao());

  // ───────────────────────────────────────────────────────────────
  // Reads
  // ───────────────────────────────────────────────────────────────

  Future<List<FuelEntry>> getFuelEntries(int vehicleId, {int? limit}) =>
      _fuel.getFuelEntries(vehicleId, limit: limit);

  Future<List<OdometerReading>> getOdometerReadings(
    int vehicleId, {
    int? limit,
  }) => _fuel.getOdometerReadings(vehicleId, limit: limit);

  Future<bool> deleteFuelEntry(int id) => _fuel.deleteFuelEntry(id);

  Future<double?> measuredEconomy(
    int vehicleId,
    List<FuelEntry> newestFirst,
  ) async {
    final correctedAt = await _fuel.latestCorrection(vehicleId);
    return economyBetweenFullTanks(
      newestFirst.reversed.where(
        (entry) => correctedAt == null || entry.recordedAt.isAfter(correctedAt),
      ),
    );
  }

  /// Litres per 100 km for the latest complete tank interval. The opening
  /// fill establishes the baseline, and partial fills count toward the total.
  static double? economyBetweenFullTanks(Iterable<FuelEntry> chronological) {
    double? start;
    double? previous;
    double? latest;
    var litres = 0.0;
    for (final entry in chronological) {
      final reading = entry.odometer;
      if (!reading.isFinite ||
          reading < 0 ||
          !entry.litres.isFinite ||
          entry.litres <= 0) {
        start = null;
        continue;
      }
      if (previous != null && reading < previous) start = null;
      previous = reading;
      if (start != null) litres += entry.litres;
      if (!entry.isFullTank) continue;
      if (start != null && reading > start) {
        final value = litres * 100 / (reading - start);
        if (value.isFinite) latest = value;
      }
      start = reading;
      litres = 0;
    }
    return latest;
  }

  Future<FuelSaveResult> correctOdometer(int vehicleId, double reading) async {
    if (!reading.isFinite || reading < 0) {
      return const FuelSaveResult.failure(FuelValidationError.odometerNegative);
    }
    final id = await _fuel.correctOdometer(vehicleId, reading);
    return id == null
        ? const FuelSaveResult.failure(FuelValidationError.unknownVehicle)
        : FuelSaveResult.success(id);
  }

  /// The reading a new entry must not fall below: the higher of the vehicle's
  /// current odometer and the highest reading in its history.
  Future<double?> currentOdometerFloor(int vehicleId) async {
    final vehicle = await _vehicles.getVehicle(vehicleId);
    final peak = await _fuel.getHighestReading(vehicleId);

    final current = vehicle?.odometer;
    if (current == null) return peak;
    if (peak == null) return current;
    return current > peak ? current : peak;
  }

  // ───────────────────────────────────────────────────────────────
  // Writes
  // ───────────────────────────────────────────────────────────────

  /// Records a refuelling event.
  ///
  /// Also writes a `fuelFill` odometer reading and advances the vehicle's
  /// current odometer, both inside the DAO's transaction.
  Future<FuelSaveResult> addFuelEntry({
    required int vehicleId,
    required DateTime recordedAt,
    required double odometer,
    required double litres,
    double? pricePerLitre,
    double? totalCost,
    bool isFullTank = false,
  }) async {
    final vehicle = await _vehicles.getVehicle(vehicleId);
    if (vehicle == null) {
      return const FuelSaveResult.failure(FuelValidationError.unknownVehicle);
    }

    final invalid = validateEntry(
      recordedAt: recordedAt,
      odometer: odometer,
      litres: litres,
      pricePerLitre: pricePerLitre,
      totalCost: totalCost,
    );
    if (invalid != null) return FuelSaveResult.failure(invalid);

    final floor = await currentOdometerFloor(vehicleId);
    if (floor != null && odometer < floor) {
      // Stage 2B.1 keeps the safe default: no silent rollback, and no
      // correction flow yet.
      return const FuelSaveResult.failure(
        FuelValidationError.odometerBelowCurrent,
      );
    }

    final id = await _fuel.addFuelEntry(
      FuelEntry(
        vehicleId: vehicleId,
        recordedAt: recordedAt,
        odometer: odometer,
        litres: litres,
        pricePerLitre: pricePerLitre,
        // Derived when the price is known, so the stored total and the
        // displayed total always agree.
        totalCost: totalCost ?? computeTotalCost(litres, pricePerLitre),
        isFullTank: isFullTank,
      ),
    );

    return FuelSaveResult.success(id);
  }

  /// Records a manual odometer change and advances the vehicle's reading.
  Future<FuelSaveResult> addManualOdometerReading({
    required int vehicleId,
    required double reading,
    DateTime? recordedAt,
  }) async {
    final when = recordedAt ?? DateTime.now();

    if (!reading.isFinite || reading < 0) {
      return const FuelSaveResult.failure(FuelValidationError.odometerNegative);
    }

    final vehicle = await _vehicles.getVehicle(vehicleId);
    if (vehicle == null) {
      return const FuelSaveResult.failure(FuelValidationError.unknownVehicle);
    }

    final floor = await currentOdometerFloor(vehicleId);
    if (floor != null && reading < floor) {
      return const FuelSaveResult.failure(
        FuelValidationError.odometerBelowCurrent,
      );
    }

    final id = await _fuel.addManualReading(
      vehicleId: vehicleId,
      reading: reading,
      recordedAt: when,
    );

    return FuelSaveResult.success(id);
  }

  // ───────────────────────────────────────────────────────────────
  // Validation
  // ───────────────────────────────────────────────────────────────

  /// Field-level checks, independent of any stored state.
  ///
  /// Returns the first problem found, or null when the values are usable.
  static FuelValidationError? validateEntry({
    required DateTime recordedAt,
    required double odometer,
    required double litres,
    double? pricePerLitre,
    double? totalCost,
  }) {
    if (!litres.isFinite || litres <= 0) {
      return FuelValidationError.litresNotPositive;
    }
    if (!odometer.isFinite || odometer < 0) {
      return FuelValidationError.odometerNegative;
    }
    if (pricePerLitre != null &&
        (!pricePerLitre.isFinite || pricePerLitre < 0)) {
      return FuelValidationError.priceNegative;
    }
    if (totalCost != null && (!totalCost.isFinite || totalCost < 0)) {
      return FuelValidationError.totalCostNegative;
    }

    final year = recordedAt.year;
    if (year < 1900 || year > 2200) return FuelValidationError.invalidDate;

    return null;
  }

  /// litres × price, or null when the price is unknown.
  static double? computeTotalCost(double litres, double? pricePerLitre) {
    if (pricePerLitre == null || !pricePerLitre.isFinite) return null;
    if (!litres.isFinite || litres <= 0) return null;
    return litres * pricePerLitre;
  }
}
