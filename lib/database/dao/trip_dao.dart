import 'package:sqflite/sqflite.dart';

import '../../core/location/route_view.dart';
import '../../models/trip.dart';
import '../../models/trip_leg.dart';
import '../database_constants.dart';
import 'base_dao.dart';
import 'dao.dart';

class TripDao extends Dao implements BaseDao<Trip> {
  Future<int> insertWithLeg(Trip trip, TripLeg leg) async {
    final database = await db;
    return database.transaction((txn) async {
      final id = await txn.insert(DatabaseConstants.tripsTable, trip.toMap());
      await txn.insert(DatabaseConstants.tripSegmentsTable, leg.toMap(id));
      return id;
    });
  }

  Future<List<TripLeg>> getLegs(int tripId) async {
    final database = await db;
    final rows = await database.query(
      DatabaseConstants.tripSegmentsTable,
      where: '${DatabaseConstants.tripSegmentTripId} = ?',
      whereArgs: [tripId],
      orderBy:
          '${DatabaseConstants.tripSegmentStartTime}, ${DatabaseConstants.tripSegmentId}',
    );
    return rows.map(TripLeg.fromMap).toList();
  }

  Future<Map<int, Set<int>>> getLegVehicles() async {
    final database = await db;
    final rows = await database.query(
      DatabaseConstants.tripSegmentsTable,
      columns: [
        DatabaseConstants.tripSegmentTripId,
        DatabaseConstants.tripSegmentVehicleId,
      ],
      distinct: true,
    );
    final vehicles = <int, Set<int>>{};
    for (final row in rows) {
      final ids = vehicles.putIfAbsent(
        row[DatabaseConstants.tripSegmentTripId] as int,
        () => {},
      );
      if (row[DatabaseConstants.tripSegmentVehicleId] case final int id) {
        ids.add(id);
      }
    }
    return vehicles;
  }

  Future<void> switchLeg(
    int tripId,
    TripLeg next, {
    TripLeg? previousFallback,
  }) async {
    final database = await db;
    await database.transaction((txn) async {
      if (previousFallback != null) {
        await txn.insert(
          DatabaseConstants.tripSegmentsTable,
          previousFallback.toMap(tripId),
        );
      } else {
        await _closeLeg(txn, tripId, next.start);
      }
      await txn.insert(DatabaseConstants.tripSegmentsTable, next.toMap(tripId));
      final vehicleId = next.vehicleId;
      if (vehicleId != null) {
        await txn.update(
          DatabaseConstants.tripsTable,
          {DatabaseConstants.tripVehicleId: vehicleId},
          where:
              '${DatabaseConstants.tripId} = ? AND ${DatabaseConstants.tripVehicleId} IS NULL',
          whereArgs: [tripId],
        );
      }
    });
  }

  Future<void> replaceLegs(int tripId, List<TripLeg> legs) async {
    final database = await db;
    await database.transaction((txn) async {
      final updated = await txn.update(
        DatabaseConstants.tripsTable,
        {
          DatabaseConstants.tripVehicleId: legs
              .map((leg) => leg.vehicleId)
              .whereType<int>()
              .firstOrNull,
        },
        where:
            '${DatabaseConstants.tripId} = ? AND ${DatabaseConstants.tripEndTime} IS NOT NULL',
        whereArgs: [tripId],
      );
      if (updated != 1) throw StateError('Only saved trips can be edited.');
      final batch = txn.batch();
      batch.delete(
        DatabaseConstants.tripSegmentsTable,
        where: '${DatabaseConstants.tripSegmentTripId} = ?',
        whereArgs: [tripId],
      );
      for (final leg in legs) {
        batch.insert(DatabaseConstants.tripSegmentsTable, leg.toMap(tripId));
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> updateFilteredRoute(
    int tripId,
    Map<String, Object?> totals,
    Map<int, bool> accepted, {
    required RouteView? previousView,
  }) async {
    final database = await db;
    await database.transaction((txn) async {
      final updated = await txn.update(
        DatabaseConstants.tripsTable,
        totals,
        where:
            '${DatabaseConstants.tripId} = ? AND ${DatabaseConstants.tripSavedRoute} IS ? '
            'AND ${DatabaseConstants.tripEndTime} IS NOT NULL',
        whereArgs: [tripId, previousView?.name],
      );
      if (updated != 1) {
        throw StateError('The saved trip changed. Reopen it and try again.');
      }
      final batch = txn.batch();
      for (final entry in accepted.entries) {
        batch.update(
          DatabaseConstants.locationPointsTable,
          {DatabaseConstants.pointIsFiltered: entry.value ? 0 : 1},
          where:
              '${DatabaseConstants.pointTripId} = ? AND ${DatabaseConstants.pointId} = ?',
          whereArgs: [tripId, entry.key],
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> _closeLeg(DatabaseExecutor txn, int tripId, DateTime at) async {
    await txn.update(
      DatabaseConstants.tripSegmentsTable,
      {DatabaseConstants.tripSegmentEndTime: at.millisecondsSinceEpoch},
      where:
          '${DatabaseConstants.tripSegmentTripId} = ? AND ${DatabaseConstants.tripSegmentEndTime} IS NULL',
      whereArgs: [tripId],
    );
  }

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
      if (trip.endTime case final end?) await _closeLeg(txn, trip.id!, end);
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

    final result = await database.rawQuery(
      '''
      SELECT t.* FROM ${DatabaseConstants.tripsTable} t
      WHERE EXISTS (
        SELECT 1 FROM ${DatabaseConstants.tripSegmentsTable} s
        WHERE s.${DatabaseConstants.tripSegmentTripId} = t.${DatabaseConstants.tripId}
          AND s.${DatabaseConstants.tripSegmentVehicleId} = ?
          AND s.${DatabaseConstants.tripSegmentTravelMode} = 'car'
      ) OR (
        t.${DatabaseConstants.tripVehicleId} = ? AND NOT EXISTS (
          SELECT 1 FROM ${DatabaseConstants.tripSegmentsTable} s
          WHERE s.${DatabaseConstants.tripSegmentTripId} = t.${DatabaseConstants.tripId}
        )
      )
      ORDER BY t.${DatabaseConstants.tripStartTime} DESC
      ''',
      [vehicleId, vehicleId],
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
