import 'package:sqflite/sqflite.dart';

import '../../models/fuel_entry.dart';
import '../../models/odometer_reading.dart';
import '../database_constants.dart';
import 'dao.dart';

/// Fuel entries and odometer history.
///
/// Both live here because saving a fill writes to both tables plus the
/// vehicle's current reading, and that has to happen atomically.
class FuelDao extends Dao {
  // ───────────────────────────────────────────────────────────────
  // Fuel entries
  // ───────────────────────────────────────────────────────────────

  /// Saves a fill, records the matching odometer reading, and advances the
  /// vehicle's current odometer.
  ///
  /// One transaction, so a partial write cannot leave a fill without its
  /// history row or a vehicle reading ahead of the entry that justified it.
  /// The vehicle reading only ever moves forward.
  Future<int> insertFuelEntry(FuelEntry entry) async {
    final database = await db;

    return database.transaction<int>((txn) async {
      final id = await txn.insert(
        DatabaseConstants.fuelEntriesTable,
        entry.toMap()..remove(DatabaseConstants.fuelEntryId),
      );

      await txn.insert(DatabaseConstants.odometerReadingsTable, {
        DatabaseConstants.odometerReadingVehicleId: entry.vehicleId,
        DatabaseConstants.odometerReadingValue: entry.odometer,
        DatabaseConstants.odometerReadingRecordedAt:
            entry.recordedAt.millisecondsSinceEpoch,
        DatabaseConstants.odometerReadingSource: OdometerSource.fuelFill.name,
      });

      await _advanceVehicleOdometer(txn, entry.vehicleId, entry.odometer);

      return id;
    });
  }

  /// Fuel entries for a vehicle, newest first.
  Future<List<FuelEntry>> getFuelEntries(int vehicleId, {int? limit}) async {
    final database = await db;

    final rows = await database.query(
      DatabaseConstants.fuelEntriesTable,
      where: '${DatabaseConstants.fuelEntryVehicleId} = ?',
      whereArgs: [vehicleId],
      orderBy:
          '${DatabaseConstants.fuelEntryRecordedAt} DESC, '
          '${DatabaseConstants.fuelEntryId} DESC',
      limit: limit,
    );

    return rows.map(FuelEntry.fromMap).toList();
  }

  Future<FuelEntry?> getFuelEntry(int id) async {
    final database = await db;

    final rows = await database.query(
      DatabaseConstants.fuelEntriesTable,
      where: '${DatabaseConstants.fuelEntryId} = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (rows.isEmpty) return null;
    return FuelEntry.fromMap(rows.first);
  }

  /// Deletes a fill.
  ///
  /// The odometer reading it created is deliberately left in place: history is
  /// append-only, and the vehicle genuinely was at that reading.
  Future<bool> deleteFuelEntry(int id) async {
    final database = await db;

    final rows = await database.delete(
      DatabaseConstants.fuelEntriesTable,
      where: '${DatabaseConstants.fuelEntryId} = ?',
      whereArgs: [id],
    );

    return rows > 0;
  }

  // ───────────────────────────────────────────────────────────────
  // Odometer history
  // ───────────────────────────────────────────────────────────────

  /// Records a manual reading and advances the vehicle's current odometer.
  Future<int> insertManualReading({
    required int vehicleId,
    required double reading,
    required DateTime recordedAt,
  }) async {
    final database = await db;

    return database.transaction<int>((txn) async {
      final id = await txn.insert(DatabaseConstants.odometerReadingsTable, {
        DatabaseConstants.odometerReadingVehicleId: vehicleId,
        DatabaseConstants.odometerReadingValue: reading,
        DatabaseConstants.odometerReadingRecordedAt:
            recordedAt.millisecondsSinceEpoch,
        DatabaseConstants.odometerReadingSource: OdometerSource.manual.name,
      });

      await _advanceVehicleOdometer(txn, vehicleId, reading);

      return id;
    });
  }

  Future<int?> correctOdometer(int vehicleId, double reading) async {
    final database = await db;
    return database.transaction((txn) async {
      final updated = await txn.update(
        DatabaseConstants.vehiclesTable,
        {DatabaseConstants.vehicleOdometer: reading},
        where: '${DatabaseConstants.vehicleId} = ?',
        whereArgs: [vehicleId],
      );
      if (updated == 0) return null;
      return txn.insert(
        DatabaseConstants.odometerReadingsTable,
        OdometerReading(
          vehicleId: vehicleId,
          reading: reading,
          recordedAt: DateTime.now(),
          source: OdometerSource.correction,
        ).toMap()..remove(DatabaseConstants.odometerReadingId),
      );
    });
  }

  Future<DateTime?> latestCorrection(int vehicleId) async {
    final database = await db;
    final rows = await database.query(
      DatabaseConstants.odometerReadingsTable,
      columns: [DatabaseConstants.odometerReadingRecordedAt],
      where:
          '${DatabaseConstants.odometerReadingVehicleId} = ? '
          'AND ${DatabaseConstants.odometerReadingSource} = ?',
      whereArgs: [vehicleId, OdometerSource.correction.name],
      orderBy: '${DatabaseConstants.odometerReadingId} DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DateTime.fromMillisecondsSinceEpoch(
      rows.single[DatabaseConstants.odometerReadingRecordedAt] as int,
    );
  }

  /// Odometer history for a vehicle, newest first.
  Future<List<OdometerReading>> getOdometerReadings(
    int vehicleId, {
    int? limit,
  }) async {
    final database = await db;

    final rows = await database.query(
      DatabaseConstants.odometerReadingsTable,
      where: '${DatabaseConstants.odometerReadingVehicleId} = ?',
      whereArgs: [vehicleId],
      orderBy:
          '${DatabaseConstants.odometerReadingRecordedAt} DESC, '
          '${DatabaseConstants.odometerReadingId} DESC',
      limit: limit,
    );

    return rows.map(OdometerReading.fromMap).toList();
  }

  /// Highest reading for a vehicle since its most recent correction.
  ///
  /// Used for validation, so a fill cannot be logged below a reading the
  /// vehicle has already passed.
  Future<double?> getHighestReading(int vehicleId) async {
    final database = await db;

    final rows = await database.rawQuery(
      '''
      SELECT MAX(${DatabaseConstants.odometerReadingValue}) AS peak
      FROM ${DatabaseConstants.odometerReadingsTable}
      WHERE ${DatabaseConstants.odometerReadingVehicleId} = ?
        AND ${DatabaseConstants.odometerReadingId} >= COALESCE((
          SELECT MAX(${DatabaseConstants.odometerReadingId})
          FROM ${DatabaseConstants.odometerReadingsTable}
          WHERE ${DatabaseConstants.odometerReadingVehicleId} = ?
            AND ${DatabaseConstants.odometerReadingSource} = ?
        ), 0)
      ''',
      [vehicleId, vehicleId, OdometerSource.correction.name],
    );

    final peak = rows.first['peak'];
    if (peak is num) return peak.toDouble();
    return null;
  }

  /// Moves the vehicle's odometer forward, never backward.
  Future<void> _advanceVehicleOdometer(
    DatabaseExecutor txn,
    int vehicleId,
    double reading,
  ) async {
    await txn.rawUpdate(
      '''
      UPDATE ${DatabaseConstants.vehiclesTable}
      SET ${DatabaseConstants.vehicleOdometer} = ?
      WHERE ${DatabaseConstants.vehicleId} = ?
        AND (
          ${DatabaseConstants.vehicleOdometer} IS NULL
          OR ${DatabaseConstants.vehicleOdometer} < ?
        )
      ''',
      [reading, vehicleId, reading],
    );
  }
}
