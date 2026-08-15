import '../../models/vehicle.dart';
import '../database_constants.dart';
import 'base_dao.dart';
import 'dao.dart';

class VehicleDao extends Dao implements BaseDao<Vehicle> {
  /// The default flag is deliberately not writable here.
  ///
  /// It is owned by [setDefault]/[clearDefault], which keep at most one
  /// default. Letting a plain insert or update set it would make the
  /// invariant depend on every caller remembering to clear the others.
  Map<String, dynamic> _writableMap(Vehicle vehicle) =>
      vehicle.toMap()..remove(DatabaseConstants.vehicleIsDefault);

  @override
  Future<int> insert(Vehicle vehicle) async {
    final database = await db;

    return await database.insert(
      DatabaseConstants.vehiclesTable,
      _writableMap(vehicle)..remove(DatabaseConstants.vehicleId),
    );
  }

  @override
  Future<bool> update(Vehicle vehicle) async {
    if (vehicle.id == null) return false;

    final database = await db;

    final rows = await database.update(
      DatabaseConstants.vehiclesTable,
      _writableMap(vehicle),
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

  /// Vehicles with the default first, then alphabetical.
  @override
  Future<List<Vehicle>> getAll() async {
    final database = await db;

    final result = await database.query(
      DatabaseConstants.vehiclesTable,
      orderBy:
          '${DatabaseConstants.vehicleIsDefault} DESC, '
          '${DatabaseConstants.vehicleName} COLLATE NOCASE ASC',
    );

    return result.map((vehicle) => Vehicle.fromMap(vehicle)).toList();
  }

  /// The default vehicle, or null when none is set.
  Future<Vehicle?> getDefault() async {
    final database = await db;

    final result = await database.query(
      DatabaseConstants.vehiclesTable,
      where: '${DatabaseConstants.vehicleIsDefault} = 1',
      limit: 1,
    );

    if (result.isEmpty) return null;

    return Vehicle.fromMap(result.first);
  }

  /// Makes [id] the only default.
  ///
  /// Runs in a transaction so the database never briefly holds two defaults,
  /// and so a failure part-way cannot leave the previous default cleared with
  /// no replacement. Uniqueness lives here rather than in the UI.
  Future<void> setDefault(int id) async {
    final database = await db;

    await database.transaction((txn) async {
      await txn.update(
        DatabaseConstants.vehiclesTable,
        {DatabaseConstants.vehicleIsDefault: 0},
        where: '${DatabaseConstants.vehicleIsDefault} = 1',
      );

      await txn.update(
        DatabaseConstants.vehiclesTable,
        {DatabaseConstants.vehicleIsDefault: 1},
        where: '${DatabaseConstants.vehicleId} = ?',
        whereArgs: [id],
      );
    });
  }

  /// Leaves the app with no default, which is a valid state.
  Future<void> clearDefault() async {
    final database = await db;

    await database.update(
      DatabaseConstants.vehiclesTable,
      {DatabaseConstants.vehicleIsDefault: 0},
      where: '${DatabaseConstants.vehicleIsDefault} = 1',
    );
  }
}
