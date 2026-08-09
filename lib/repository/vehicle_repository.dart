import '../database/dao/vehicle_dao.dart';
import '../models/vehicle.dart';

class VehicleRepository {
  final VehicleDao _vehicleDao;

  VehicleRepository(this._vehicleDao);

  /// Adds a new vehicle.
  /// Returns the generated vehicle ID.
  Future<int> addVehicle(Vehicle vehicle) async {
    return await _vehicleDao.insert(vehicle);
  }

  /// Updates an existing vehicle.
  Future<bool> updateVehicle(Vehicle vehicle) async {
    return await _vehicleDao.update(vehicle);
  }

  /// Deletes a vehicle.
  Future<bool> deleteVehicle(int vehicleId) async {
    return await _vehicleDao.delete(vehicleId);
  }

  /// Returns a vehicle by its ID.
  Future<Vehicle?> getVehicle(int vehicleId) async {
    return await _vehicleDao.getById(vehicleId);
  }

  /// Returns all saved vehicles.
  Future<List<Vehicle>> getAllVehicles() async {
    return await _vehicleDao.getAll();
  }
}
