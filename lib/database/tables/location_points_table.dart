import 'package:car_tracker/database/database_constants.dart';

class LocationPointsTable {
  LocationPointsTable._();

  static const String createTable =
      '''
CREATE TABLE ${DatabaseConstants.locationPointsTable} (

  ${DatabaseConstants.pointId} INTEGER PRIMARY KEY AUTOINCREMENT,

  ${DatabaseConstants.pointTripId} INTEGER NOT NULL,

  ${DatabaseConstants.pointLatitude} REAL NOT NULL,
  ${DatabaseConstants.pointLongitude} REAL NOT NULL,

  ${DatabaseConstants.pointAltitude} REAL NOT NULL,

  ${DatabaseConstants.pointSpeed} REAL NOT NULL,

  ${DatabaseConstants.pointBearing} REAL NOT NULL,

  ${DatabaseConstants.pointAccuracy} REAL NOT NULL,
  ${DatabaseConstants.pointVerticalAccuracy} REAL,
  ${DatabaseConstants.pointSpeedAccuracy} REAL,

  ${DatabaseConstants.pointTimestamp} INTEGER NOT NULL,

  ${DatabaseConstants.pointIsFiltered} INTEGER NOT NULL DEFAULT 0,

  FOREIGN KEY (${DatabaseConstants.pointTripId})
  REFERENCES ${DatabaseConstants.tripsTable}(${DatabaseConstants.tripId})
  ON DELETE CASCADE
);
''';
}
