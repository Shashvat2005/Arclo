import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/models/trip_segment.dart';

import 'dao.dart';

/// Reads and writes the travel-mode segments of a journey.
///
/// Deleting a trip removes its segments through the table's
/// `ON DELETE CASCADE`, so nothing here has to remember to clean up, and a
/// segment can never outlive or attach itself to another trip.
class TripSegmentDao extends Dao {
  Future<int> insert(TripSegment segment) async {
    final database = await db;

    final values = segment.toMap()..remove(DatabaseConstants.tripSegmentId);
    return database.insert(DatabaseConstants.tripSegmentsTable, values);
  }

  Future<bool> update(TripSegment segment) async {
    if (segment.id == null) return false;

    final database = await db;
    final rows = await database.update(
      DatabaseConstants.tripSegmentsTable,
      segment.toMap(),
      where: '${DatabaseConstants.tripSegmentId} = ?',
      whereArgs: [segment.id],
    );

    return rows > 0;
  }

  /// Every segment of a trip, in the order they were travelled.
  Future<List<TripSegment>> forTrip(int tripId) async {
    final database = await db;

    final rows = await database.query(
      DatabaseConstants.tripSegmentsTable,
      where: '${DatabaseConstants.tripSegmentTripId} = ?',
      whereArgs: [tripId],
      orderBy: '${DatabaseConstants.tripSegmentStartTime} ASC',
    );

    return rows.map(TripSegment.fromMap).toList();
  }

  /// The segment still running on [tripId], if there is one.
  ///
  /// At most one can exist: `idx_trip_segment_open` is a partial unique index
  /// over open rows, so a second one cannot be inserted.
  Future<TripSegment?> openSegment(int tripId) async {
    final database = await db;

    final rows = await database.query(
      DatabaseConstants.tripSegmentsTable,
      where:
          '${DatabaseConstants.tripSegmentTripId} = ? '
          'AND ${DatabaseConstants.tripSegmentEndTime} IS NULL',
      whereArgs: [tripId],
      limit: 1,
    );

    return rows.isEmpty ? null : TripSegment.fromMap(rows.first);
  }

  /// The travel modes each trip was recorded under, in order, for many trips.
  ///
  /// One query rather than one per row: Trip History draws a card for every
  /// trip in the library, and asking the database per card is how a list
  /// becomes slow on exactly the devices that can least afford it.
  ///
  /// Trips with no segment rows are absent from the result rather than present
  /// and empty. That is every trip recorded before v13, and the caller already
  /// knows what to show for them — the mode on the trip itself.
  Future<Map<int, List<TravelMode>>> modesForTrips(Iterable<int> tripIds) async {
    final ids = tripIds.toList();
    if (ids.isEmpty) return const {};

    final database = await db;
    final placeholders = List.filled(ids.length, '?').join(', ');

    final rows = await database.rawQuery(
      'SELECT ${DatabaseConstants.tripSegmentTripId}, '
      '${DatabaseConstants.tripSegmentTravelMode} '
      'FROM ${DatabaseConstants.tripSegmentsTable} '
      'WHERE ${DatabaseConstants.tripSegmentTripId} IN ($placeholders) '
      'ORDER BY ${DatabaseConstants.tripSegmentTripId} ASC, '
      '${DatabaseConstants.tripSegmentStartTime} ASC',
      ids,
    );

    final modes = <int, List<TravelMode>>{};
    for (final row in rows) {
      final tripId = row[DatabaseConstants.tripSegmentTripId] as int;
      modes
          .putIfAbsent(tripId, () => <TravelMode>[])
          .add(
            TravelMode.fromName(
              row[DatabaseConstants.tripSegmentTravelMode] as String?,
            ),
          );
    }

    return modes;
  }

  Future<bool> delete(int id) async {
    final database = await db;

    final rows = await database.delete(
      DatabaseConstants.tripSegmentsTable,
      where: '${DatabaseConstants.tripSegmentId} = ?',
      whereArgs: [id],
    );

    return rows > 0;
  }
}
