import 'package:car_tracker/database/database_constants.dart';

class VehiclesTable {
  VehiclesTable._();

  static const String createTable =
      '''
    CREATE TABLE ${DatabaseConstants.vehiclesTable} (
      ${DatabaseConstants.vehicleId} INTEGER PRIMARY KEY AUTOINCREMENT,
      ${DatabaseConstants.vehicleName} TEXT NOT NULL,
      ${DatabaseConstants.vehicleFuelEconomy} REAL,
      ${DatabaseConstants.vehicleFuelPrice} REAL
    );
  ''';
}
