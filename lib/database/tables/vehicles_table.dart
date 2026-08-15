import 'package:car_tracker/database/database_constants.dart';

class VehiclesTable {
  VehiclesTable._();

  static const String createTable =
      '''
    CREATE TABLE ${DatabaseConstants.vehiclesTable} (
      ${DatabaseConstants.vehicleId} INTEGER PRIMARY KEY AUTOINCREMENT,
      ${DatabaseConstants.vehicleName} TEXT NOT NULL,
      ${DatabaseConstants.vehicleFuelEconomy} REAL,
      ${DatabaseConstants.vehicleFuelPrice} REAL,

      ${DatabaseConstants.vehicleMake} TEXT,
      ${DatabaseConstants.vehicleModel} TEXT,
      ${DatabaseConstants.vehicleVariant} TEXT,
      ${DatabaseConstants.vehicleModelYear} INTEGER,
      ${DatabaseConstants.vehicleRegistration} TEXT,
      ${DatabaseConstants.vehicleColor} TEXT,

      ${DatabaseConstants.vehicleFuelType} TEXT,
      ${DatabaseConstants.vehicleTransmission} TEXT,
      ${DatabaseConstants.vehicleDriveType} TEXT,

      ${DatabaseConstants.vehicleFuelEconomyUnit} TEXT,
      ${DatabaseConstants.vehicleTankCapacity} REAL,
      ${DatabaseConstants.vehicleOdometer} REAL,

      ${DatabaseConstants.vehicleIsDefault} INTEGER NOT NULL DEFAULT 0
    );
  ''';
}
