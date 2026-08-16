import 'package:car_tracker/database/database_constants.dart';

class StopsTable {
  StopsTable._();

  /// Stops recorded during a trip.
  ///
  /// [DatabaseConstants.stopEndTime] is nullable so a stop that is still open
  /// when the app is killed mid-trip stays recognisable as unfinished rather
  /// than being given a fabricated end.
  ///
  /// Duration is deliberately not a column: it is `endTime - startTime` and
  /// nothing else, and a stored copy is one write away from disagreeing with
  /// the two values it came from.
  static const String createTable =
      '''
    CREATE TABLE ${DatabaseConstants.stopsTable} (

      ${DatabaseConstants.stopId} INTEGER PRIMARY KEY AUTOINCREMENT,

      ${DatabaseConstants.stopTripId} INTEGER NOT NULL,

      ${DatabaseConstants.stopStartTime} INTEGER NOT NULL,
      ${DatabaseConstants.stopEndTime} INTEGER,

      ${DatabaseConstants.stopLatitude} REAL NOT NULL,
      ${DatabaseConstants.stopLongitude} REAL NOT NULL,

      ${DatabaseConstants.stopAccuracy} REAL NOT NULL,
      ${DatabaseConstants.stopAverageAccuracy} REAL NOT NULL,
      ${DatabaseConstants.stopSampleCount} INTEGER NOT NULL,

      FOREIGN KEY (${DatabaseConstants.stopTripId})
      REFERENCES ${DatabaseConstants.tripsTable}(${DatabaseConstants.tripId})
      ON DELETE CASCADE
    );
  ''';
}
