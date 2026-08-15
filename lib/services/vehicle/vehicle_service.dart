import 'package:car_tracker/database/dao/trip_dao.dart';
import 'package:car_tracker/database/dao/vehicle_dao.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/trip_analysis.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/repository/trip_repository.dart';
import 'package:car_tracker/repository/vehicle_repository.dart';
import 'package:car_tracker/services/vehicle/vehicle_analyzer.dart';

/// Vehicle profiles, the default-vehicle preference, and lifetime statistics.
///
/// The single entry point the UI uses for vehicles, so no widget talks to a
/// repository or DAO directly.
class VehicleService {
  VehicleService._();

  static final VehicleService instance = VehicleService._();

  final VehicleRepository _vehicles = VehicleRepository(VehicleDao());
  final TripRepository _trips = TripRepository(TripDao());

  /// Longest accepted free-text field, to keep pathological input out.
  static const int maxFieldLength = 60;

  // ───────────────────────────────────────────────────────────────
  // CRUD
  // ───────────────────────────────────────────────────────────────

  Future<List<Vehicle>> getVehicles() => _vehicles.getAllVehicles();

  Future<Vehicle?> getVehicle(int id) => _vehicles.getVehicle(id);

  /// Creates a vehicle. Returns null when the name is blank.
  Future<int?> createVehicle(Vehicle vehicle) async {
    if (normalizeText(vehicle.name) == null) return null;
    return _vehicles.addVehicle(vehicle);
  }

  /// Saves an edited vehicle, including its default flag.
  Future<bool> updateVehicle(Vehicle vehicle) async {
    if (normalizeText(vehicle.name) == null) return false;
    return _vehicles.updateVehicle(vehicle);
  }

  /// Deletes a vehicle.
  ///
  /// Trips reference vehicles with ON DELETE RESTRICT, so this fails while the
  /// vehicle still has trips. Callers report that rather than cascading, which
  /// would silently destroy trip history.
  Future<bool> deleteVehicle(int vehicleId) async {
    return _vehicles.deleteVehicle(vehicleId);
  }

  /// Whether the vehicle can be removed, i.e. it has no trips.
  Future<bool> canDeleteVehicle(int vehicleId) async {
    final trips = await _trips.getTripsForVehicle(vehicleId);
    return trips.isEmpty;
  }

  // ───────────────────────────────────────────────────────────────
  // Default vehicle
  // ───────────────────────────────────────────────────────────────

  Future<Vehicle?> getDefaultVehicle() => _vehicles.getDefaultVehicle();

  Future<void> setDefaultVehicle(int vehicleId) =>
      _vehicles.setDefaultVehicle(vehicleId);

  Future<void> clearDefaultVehicle() => _vehicles.clearDefaultVehicle();

  /// The vehicle a new trip should start with.
  ///
  /// Prefers the user's default; otherwise the only vehicle when there is
  /// exactly one, since choosing from a list of one is pointless. Returns null
  /// when the user genuinely has to pick.
  Future<Vehicle?> suggestedVehicle() async {
    final preferred = await _vehicles.getDefaultVehicle();
    if (preferred != null) return preferred;

    final all = await _vehicles.getAllVehicles();
    return all.length == 1 ? all.first : null;
  }

  // ───────────────────────────────────────────────────────────────
  // Statistics
  // ───────────────────────────────────────────────────────────────

  /// Lifetime statistics for one vehicle, aggregated from its completed trips.
  ///
  /// Uses the same [VehicleAnalyzer] as Trip Details, so the numbers agree.
  Future<VehicleAnalysis> analyze(Vehicle vehicle) async {
    final id = vehicle.id;
    final trips = id == null
        ? <Trip>[]
        : await _trips.getTripsForVehicle(id);

    return const VehicleAnalyzer().analyze(vehicle: vehicle, trips: trips);
  }

  // ───────────────────────────────────────────────────────────────
  // Input normalization
  // ───────────────────────────────────────────────────────────────

  /// Trims text, rejects blanks, and caps length.
  static String? normalizeText(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return null;
    return cleaned.length > maxFieldLength
        ? cleaned.substring(0, maxFieldLength)
        : cleaned;
  }

  /// Parses a positive number, returning null for blank or invalid input.
  static double? parsePositive(String? raw) {
    if (raw == null) return null;
    final text = raw.trim();
    if (text.isEmpty) return null;

    final value = double.tryParse(text.replaceAll(',', '.'));
    if (value == null || !value.isFinite || value <= 0) return null;
    return value;
  }

  /// Parses a plausible model year, or null.
  static int? parseYear(String? raw) {
    if (raw == null) return null;
    final text = raw.trim();
    if (text.isEmpty) return null;

    final value = int.tryParse(text);
    if (value == null) return null;
    // Wide but sane: rejects typos like 21 or 20255.
    return (value >= 1900 && value <= 2100) ? value : null;
  }
}
