import '../database/dao/vehicle_dao.dart';
import '../models/vehicle.dart';

class VehicleRepository {
  final VehicleDao _vehicleDao;

  VehicleRepository(this._vehicleDao);

  /// Adds a new vehicle.
  ///
  /// Returns the generated vehicle ID. If the vehicle is marked default, the
  /// flag is applied afterwards through [setDefaultVehicle] so the one-default
  /// rule holds.
  Future<int> addVehicle(Vehicle vehicle) async {
    final id = await _vehicleDao.insert(vehicle);
    if (vehicle.isDefault) await _vehicleDao.setDefault(id);
    return id;
  }

  /// Updates an existing vehicle, including its default flag.
  Future<bool> updateVehicle(Vehicle vehicle) async {
    final updated = await _vehicleDao.update(vehicle);
    if (!updated) return false;

    final id = vehicle.id;
    if (id == null) return updated;

    // The DAO ignores isDefault on a plain update, so apply the intent here
    // where the clear-others rule can be honoured.
    final current = await _vehicleDao.getDefault();
    if (vehicle.isDefault) {
      if (current?.id != id) await _vehicleDao.setDefault(id);
    } else if (current?.id == id) {
      await _vehicleDao.clearDefault();
    }

    return true;
  }

  /// Deletes a vehicle.
  ///
  /// Trips reference vehicles with ON DELETE RESTRICT, so SQLite refuses to
  /// remove a vehicle that still has trips. That existing semantic is left
  /// as-is; callers surface the failure.
  Future<bool> deleteVehicle(int vehicleId) async {
    return await _vehicleDao.delete(vehicleId);
  }

  /// Returns a vehicle by its ID.
  Future<Vehicle?> getVehicle(int vehicleId) async {
    return await _vehicleDao.getById(vehicleId);
  }

  /// Returns all saved vehicles, default first then alphabetical.
  Future<List<Vehicle>> getAllVehicles() async {
    return await _vehicleDao.getAll();
  }

  /// The default vehicle, or null when the user has not chosen one.
  Future<Vehicle?> getDefaultVehicle() async {
    return await _vehicleDao.getDefault();
  }

  /// Makes [vehicleId] the only default.
  Future<void> setDefaultVehicle(int vehicleId) async {
    await _vehicleDao.setDefault(vehicleId);
  }

  /// Leaves no vehicle as default, which is valid.
  Future<void> clearDefaultVehicle() async {
    await _vehicleDao.clearDefault();
  }
}
