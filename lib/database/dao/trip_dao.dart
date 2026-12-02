import 'package:sqflite/sqflite.dart';

import '../../core/location/route_view.dart';
import '../../models/trip.dart';
import '../database_constants.dart';
import 'base_dao.dart';
import 'dao.dart';

class TripDao extends Dao implements BaseDao<Trip> {
  @override
  Future<int> insert(Trip trip) async {
    final database = await db;

    return await database.insert(DatabaseConstants.tripsTable, trip.toMap());
  }

  @override
  Future<bool> update(Trip trip) async {
    if (trip.id == null) return false;
    return _update(await db, trip);
  }

  Future<bool> _update(DatabaseExecutor database, Trip trip) async {
    final rows = await database.update(
      DatabaseConstants.tripsTable,
      trip.toMap(),
      where: '${DatabaseConstants.tripId} = ?',
      whereArgs: [trip.id],
    );

    return rows > 0;
  }

  /// Commits the finished trip and its retained points together.
  Future<bool> finish(Trip trip) async {
    if (trip.id == null) return false;
    final database = await db;
    return database.transaction((txn) async {
      if (!await _update(txn, trip)) return false;
      if (trip.savedRoute == RouteView.filtered) {
        await txn.delete(
          DatabaseConstants.locationPointsTable,
          where:
              '${DatabaseConstants.pointTripId} = ? '
              'AND ${DatabaseConstants.pointIsFiltered} != 0',
          whereArgs: [trip.id],
        );
      }
      return true;
    });
  }

  @override
  Future<bool> delete(int id) async {
    final database = await db;

    final rows = await database.delete(
      DatabaseConstants.tripsTable,
      where: '${DatabaseConstants.tripId} = ?',
      whereArgs: [id],
    );

    return rows > 0;
  }

  @override
  Future<Trip?> getById(int id) async {
    final database = await db;

    final result = await database.query(
      DatabaseConstants.tripsTable,
      where: '${DatabaseConstants.tripId} = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (result.isEmpty) return null;

    return Trip.fromMap(result.first);
  }

  @override
  Future<List<Trip>> getAll() async {
    final database = await db;

    final result = await database.query(
      DatabaseConstants.tripsTable,
      orderBy: '${DatabaseConstants.tripStartTime} DESC',
    );

    return result.map((trip) => Trip.fromMap(trip)).toList();
  }

  /// Returns all trips for a specific vehicle.
  Future<List<Trip>> getTripsForVehicle(int vehicleId) async {
    final database = await db;

    final result = await database.query(
      DatabaseConstants.tripsTable,
      where: '${DatabaseConstants.tripVehicleId} = ?',
      whereArgs: [vehicleId],
      orderBy: '${DatabaseConstants.tripStartTime} DESC',
    );

    return result.map((trip) => Trip.fromMap(trip)).toList();
  }

  /// Returns the most recently started trip.
  Future<Trip?> getLatestTrip() async {
    final database = await db;

    final result = await database.query(
      DatabaseConstants.tripsTable,
      orderBy: '${DatabaseConstants.tripStartTime} DESC',
      limit: 1,
    );

    if (result.isEmpty) return null;

    return Trip.fromMap(result.first);
  }

  Future<bool> exists(int id) async {
    final database = await db;

    final result = await database.query(
      DatabaseConstants.tripsTable,
      columns: [DatabaseConstants.tripId],
      where: '${DatabaseConstants.tripId} = ?',
      whereArgs: [id],
      limit: 1,
    );

    return result.isNotEmpty;
  }

  /// Deletes all trips.
  /// Mainly useful during development/testing.
  Future<void> deleteAll() async {
    final database = await db;

    await database.delete(DatabaseConstants.tripsTable);
  }

  /// Delete completed history and let SQLite cascade its related rows.
  Future<int> deleteCompleted({int? protectedTripId}) async {
    final database = await db;
    return database.delete(
      DatabaseConstants.tripsTable,
      where:
          '${DatabaseConstants.tripEndTime} IS NOT NULL'
          '${protectedTripId == null ? '' : ' AND ${DatabaseConstants.tripId} != ?'}',
      whereArgs: [if (protectedTripId != null) protectedTripId],
    );
  }
}
