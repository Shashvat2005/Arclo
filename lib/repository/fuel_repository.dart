import 'package:car_tracker/database/dao/fuel_dao.dart';
import 'package:car_tracker/models/fuel_entry.dart';
import 'package:car_tracker/models/odometer_reading.dart';

/// Fuel and odometer reads and writes, keeping SQL out of the service layer.
class FuelRepository {
  const FuelRepository(this._dao);

  final FuelDao _dao;

  Future<int> addFuelEntry(FuelEntry entry) => _dao.insertFuelEntry(entry);

  Future<List<FuelEntry>> getFuelEntries(int vehicleId, {int? limit}) =>
      _dao.getFuelEntries(vehicleId, limit: limit);

  Future<FuelEntry?> getFuelEntry(int id) => _dao.getFuelEntry(id);

  Future<bool> deleteFuelEntry(int id) => _dao.deleteFuelEntry(id);

  Future<int> addManualReading({
    required int vehicleId,
    required double reading,
    required DateTime recordedAt,
  }) => _dao.insertManualReading(
    vehicleId: vehicleId,
    reading: reading,
    recordedAt: recordedAt,
  );

  Future<List<OdometerReading>> getOdometerReadings(
    int vehicleId, {
    int? limit,
  }) => _dao.getOdometerReadings(vehicleId, limit: limit);

  Future<double?> getHighestReading(int vehicleId) =>
      _dao.getHighestReading(vehicleId);

  Future<int?> correctOdometer(int vehicleId, double reading) =>
      _dao.correctOdometer(vehicleId, reading);

  Future<DateTime?> latestCorrection(int vehicleId) =>
      _dao.latestCorrection(vehicleId);
}
