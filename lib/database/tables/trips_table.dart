import 'package:car_tracker/database/database_constants.dart';

class TripsTable {
  TripsTable._();

  static const String createTable =
      '''
    CREATE TABLE ${DatabaseConstants.tripsTable} (

      ${DatabaseConstants.tripId} INTEGER PRIMARY KEY AUTOINCREMENT,

      ${DatabaseConstants.tripName} TEXT NOT NULL,

      ${DatabaseConstants.tripVehicleId} INTEGER NOT NULL,

      ${DatabaseConstants.tripStartTime} INTEGER,
      ${DatabaseConstants.tripEndTime} INTEGER,

      ${DatabaseConstants.tripCreatedAt} INTEGER NOT NULL,

      ${DatabaseConstants.tripStartLatitude} REAL NOT NULL,
      ${DatabaseConstants.tripStartLongitude} REAL NOT NULL,

      ${DatabaseConstants.tripEndLatitude} REAL,
      ${DatabaseConstants.tripEndLongitude} REAL,

      ${DatabaseConstants.tripTotalDistance} REAL,

      ${DatabaseConstants.tripTotalDuration} INTEGER,
      ${DatabaseConstants.tripMovingDuration} INTEGER,
      ${DatabaseConstants.tripStopDuration} INTEGER,
      ${DatabaseConstants.tripPausedDuration} INTEGER,

      ${DatabaseConstants.tripAverageSpeed} REAL,
      ${DatabaseConstants.tripMovingAverageSpeed} REAL,
      ${DatabaseConstants.tripMaxSpeed} REAL,

      ${DatabaseConstants.tripMaxElevation} REAL,
      ${DatabaseConstants.tripMinElevation} REAL,

      ${DatabaseConstants.tripPointCount} INTEGER,
      ${DatabaseConstants.tripObservedPointCount} INTEGER,

      ${DatabaseConstants.tripIsFavorite} INTEGER NOT NULL DEFAULT 0,
      ${DatabaseConstants.tripNotes} TEXT,

      ${DatabaseConstants.tripTravelMode} TEXT,

      FOREIGN KEY (${DatabaseConstants.tripVehicleId})
      REFERENCES ${DatabaseConstants.vehiclesTable}(${DatabaseConstants.vehicleId})
      ON DELETE RESTRICT
    );
  ''';
}
