import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/models/recorded_stop.dart';

import 'dao.dart';

/// Reads and writes the stops recorded during a trip.
///
/// Deleting a trip removes its stops through the table's `ON DELETE CASCADE`,
/// so nothing here has to remember to clean up, and a stop can never outlive
/// or attach itself to another trip.
class StopDao extends Dao {
  Future<int> insert(RecordedStop stop) async {
    final database = await db;

    final values = stop.toMap()..remove(DatabaseConstants.stopId);
    return database.insert(DatabaseConstants.stopsTable, values);
  }

  Future<bool> update(RecordedStop stop) async {
    if (stop.id == null) return false;

    final database = await db;
    final rows = await database.update(
      DatabaseConstants.stopsTable,
      stop.toMap(),
      where: '${DatabaseConstants.stopId} = ?',
      whereArgs: [stop.id],
    );

    return rows > 0;
  }

  /// Every stop for a trip, oldest first.
  Future<List<RecordedStop>> forTrip(int tripId) async {
    final database = await db;

    final rows = await database.query(
      DatabaseConstants.stopsTable,
      where: '${DatabaseConstants.stopTripId} = ?',
      whereArgs: [tripId],
      orderBy: '${DatabaseConstants.stopStartTime} ASC',
    );

    return rows.map(RecordedStop.fromMap).toList();
  }

  Future<bool> delete(int id) async {
    final database = await db;

    final rows = await database.delete(
      DatabaseConstants.stopsTable,
      where: '${DatabaseConstants.stopId} = ?',
      whereArgs: [id],
    );

    return rows > 0;
  }
}
