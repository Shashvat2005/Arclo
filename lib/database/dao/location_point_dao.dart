import '../../models/location_point.dart';
import '../database_constants.dart';
import 'base_dao.dart';
import 'dao.dart';

class LocationPointDao extends Dao
    implements BaseDao<LocationPoint> {

  @override
  Future<int> insert(LocationPoint point) async {
    final database = await db;

    return await database.insert(
      DatabaseConstants.locationPointsTable,
      point.toMap(),
    );
  }

  @override
  Future<bool> update(LocationPoint point) async {
    if (point.id == null) return false;

    final database = await db;

    final rows = await database.update(
      DatabaseConstants.locationPointsTable,
      point.toMap(),
      where: '${DatabaseConstants.pointId} = ?',
      whereArgs: [point.id],
    );

    return rows > 0;
  }

  @override
  Future<bool> delete(int id) async {
    final database = await db;

    final rows = await database.delete(
      DatabaseConstants.locationPointsTable,
      where: '${DatabaseConstants.pointId} = ?',
      whereArgs: [id],
    );

    return rows > 0;
  }

  @override
  Future<LocationPoint?> getById(int id) async {
    final database = await db;

    final result = await database.query(
      DatabaseConstants.locationPointsTable,
      where: '${DatabaseConstants.pointId} = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (result.isEmpty) return null;

    return LocationPoint.fromMap(result.first);
  }

  @override
  Future<List<LocationPoint>> getAll() async {
    final database = await db;

    final result = await database.query(
      DatabaseConstants.locationPointsTable,
      orderBy:
          '${DatabaseConstants.pointTimestamp} ASC',
    );

    return result
        .map(LocationPoint.fromMap)
        .toList();
  }

  /// Returns every point belonging to one trip.
  Future<List<LocationPoint>> getByTripId(int tripId) async {

    final database = await db;

    final result = await database.query(
      DatabaseConstants.locationPointsTable,
      where:
          '${DatabaseConstants.pointTripId} = ?',
      whereArgs: [tripId],
      orderBy:
          '${DatabaseConstants.pointTimestamp} ASC',
    );

    return result
        .map(LocationPoint.fromMap)
        .toList();
  }

  /// Inserts many points efficiently.
  Future<int> insertBatch(List<LocationPoint> points) async {

    if (points.isEmpty) return 0;

    final database = await db;

    await database.transaction((txn) async {

      final batch = txn.batch();

      for (final point in points) {
        batch.insert(
          DatabaseConstants.locationPointsTable,
          point.toMap(),
        );
      }

      await batch.commit(
        noResult: true,
      );
    });

    return points.length;
  }

  /// Deletes every point belonging to one trip.
  Future<bool> deleteByTripId(int tripId) async {

    final database = await db;

    final rows = await database.delete(
      DatabaseConstants.locationPointsTable,
      where:
          '${DatabaseConstants.pointTripId} = ?',
      whereArgs: [tripId],
    );

    return rows > 0;
  }

  /// Returns how many points belong to one trip.
  Future<int> getPointCount(int tripId) async {

    final database = await db;

    final result = await database.rawQuery(
      '''
      SELECT COUNT(*) AS count
      FROM ${DatabaseConstants.locationPointsTable}
      WHERE ${DatabaseConstants.pointTripId} = ?
      ''',
      [tripId],
    );

    return result.first['count'] as int;
  }

  /// Deletes every stored point.
  /// Useful during development/testing.
  Future<void> deleteAll() async {
    final database = await db;

    await database.delete(
      DatabaseConstants.locationPointsTable,
    );
  }
}