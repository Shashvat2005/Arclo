import '../../models/vehicle.dart';
import '../database_constants.dart';
import 'base_dao.dart';
import 'dao.dart';

class VehicleDao extends Dao implements BaseDao<Vehicle> {

  @override
  Future<int> insert(Vehicle vehicle) async {
    final database = await db;

    return await database.insert(
      DatabaseConstants.vehiclesTable,
      vehicle.toMap(),
    );
  }

  @override
  Future<bool> update(Vehicle vehicle) async {
    if (vehicle.id == null) return false;

    final database = await db;

    final rows = await database.update(
      DatabaseConstants.vehiclesTable,
      vehicle.toMap(),
      where: '${DatabaseConstants.vehicleId} = ?',
      whereArgs: [vehicle.id],
    );

    return rows > 0;
  }

  @override
  Future<bool> delete(int id) async {
    final database = await db;

    final rows = await database.delete(
      DatabaseConstants.vehiclesTable,
      where: '${DatabaseConstants.vehicleId} = ?',
      whereArgs: [id],
    );

    return rows > 0;
  }

  @override
  Future<Vehicle?> getById(int id) async {
    final database = await db;

    final result = await database.query(
      DatabaseConstants.vehiclesTable,
      where: '${DatabaseConstants.vehicleId} = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (result.isEmpty) return null;

    return Vehicle.fromMap(result.first);
  }

  @override
  Future<List<Vehicle>> getAll() async {
    final database = await db;

    final result = await database.query(
      DatabaseConstants.vehiclesTable,
      orderBy: DatabaseConstants.vehicleName,
    );

    return result
        .map((vehicle) => Vehicle.fromMap(vehicle))
        .toList();
  }
}