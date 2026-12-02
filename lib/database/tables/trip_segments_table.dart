import 'package:car_tracker/database/database_constants.dart';

class TripSegmentsTable {
  TripSegmentsTable._();

  /// The travel modes a journey was recorded under, in order.
  ///
  /// A journey is one trip even when it is a walk, then a train, then a car.
  /// Each of those is a segment: a continuous period during which one travel
  /// mode was active, and therefore during which one filter profile and one
  /// stop profile applied. The route is not divided — it belongs to the trip,
  /// and these rows say how portions of it were interpreted.
  ///
  /// [DatabaseConstants.tripSegmentEndTime] is nullable so the segment in
  /// progress — or one left behind by a process that was killed — stays
  /// recognisable as open rather than being given a fabricated end. Duration
  /// and ordinal are deliberately not columns, for the same reason the Stops
  /// table has no duration: both are derivable, and a stored copy is one
  /// write away from disagreeing with what it came from.
  static const String createTableV13 =
      '''
    CREATE TABLE ${DatabaseConstants.tripSegmentsTable} (

      ${DatabaseConstants.tripSegmentId} INTEGER PRIMARY KEY AUTOINCREMENT,

      ${DatabaseConstants.tripSegmentTripId} INTEGER NOT NULL,

      ${DatabaseConstants.tripSegmentTravelMode} TEXT NOT NULL,

      ${DatabaseConstants.tripSegmentStartTime} INTEGER NOT NULL,
      ${DatabaseConstants.tripSegmentEndTime} INTEGER,

      FOREIGN KEY (${DatabaseConstants.tripSegmentTripId})
      REFERENCES ${DatabaseConstants.tripsTable}(${DatabaseConstants.tripId})
      ON DELETE CASCADE
    );
  ''';

  static String get createTable => createTableV13.replaceFirst(
    'FOREIGN KEY',
    '${DatabaseConstants.tripSegmentVehicleId} INTEGER '
        'REFERENCES ${DatabaseConstants.vehiclesTable}(${DatabaseConstants.vehicleId}) '
        'ON DELETE RESTRICT, FOREIGN KEY',
  );
}
