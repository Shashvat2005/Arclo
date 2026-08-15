import 'package:car_tracker/database/database_constants.dart';

/// Refuelling events for a vehicle.
///
/// Cascades on vehicle deletion, so removing a vehicle removes its fuel
/// history. The cascade cannot reach Trips, so fuel records never affect trip
/// data.
class FuelEntriesTable {
  FuelEntriesTable._();

  static const String createTable =
      '''
    CREATE TABLE ${DatabaseConstants.fuelEntriesTable} (
      ${DatabaseConstants.fuelEntryId} INTEGER PRIMARY KEY AUTOINCREMENT,
      ${DatabaseConstants.fuelEntryVehicleId} INTEGER NOT NULL,

      ${DatabaseConstants.fuelEntryRecordedAt} INTEGER NOT NULL,
      ${DatabaseConstants.fuelEntryOdometer} REAL NOT NULL,
      ${DatabaseConstants.fuelEntryLitres} REAL NOT NULL,

      ${DatabaseConstants.fuelEntryPricePerLitre} REAL,
      ${DatabaseConstants.fuelEntryTotalCost} REAL,

      ${DatabaseConstants.fuelEntryIsFullTank} INTEGER NOT NULL DEFAULT 0,

      FOREIGN KEY (${DatabaseConstants.fuelEntryVehicleId})
        REFERENCES ${DatabaseConstants.vehiclesTable}(${DatabaseConstants.vehicleId})
        ON DELETE CASCADE
    );
  ''';
}

/// Append-only odometer history.
///
/// Readings are never rewritten; a correction adds a new row. The vehicle's
/// own odometer column holds the latest value for quick access.
class OdometerReadingsTable {
  OdometerReadingsTable._();

  static const String createTable =
      '''
    CREATE TABLE ${DatabaseConstants.odometerReadingsTable} (
      ${DatabaseConstants.odometerReadingId} INTEGER PRIMARY KEY AUTOINCREMENT,
      ${DatabaseConstants.odometerReadingVehicleId} INTEGER NOT NULL,

      ${DatabaseConstants.odometerReadingValue} REAL NOT NULL,
      ${DatabaseConstants.odometerReadingRecordedAt} INTEGER NOT NULL,
      ${DatabaseConstants.odometerReadingSource} TEXT NOT NULL,

      FOREIGN KEY (${DatabaseConstants.odometerReadingVehicleId})
        REFERENCES ${DatabaseConstants.vehiclesTable}(${DatabaseConstants.vehicleId})
        ON DELETE CASCADE
    );
  ''';
}
