import 'package:car_tracker/database/database_constants.dart';

/// Historical schemas, pinned so migration fixtures stay honest.
///
/// An "old version" fixture must not be built from the current
/// `*.createTable` strings: those already contain the columns the migrations
/// are supposed to add, so the migration under test would either fail on a
/// duplicate column or silently prove nothing.

/// The Trips table as it stood from v4 through v6, before v7 added
/// [DatabaseConstants.tripPausedDuration].
const String tripsTablePreV7 =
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
  ${DatabaseConstants.tripAverageSpeed} REAL,
  ${DatabaseConstants.tripMovingAverageSpeed} REAL,
  ${DatabaseConstants.tripMaxSpeed} REAL,
  ${DatabaseConstants.tripMaxElevation} REAL,
  ${DatabaseConstants.tripMinElevation} REAL,
  ${DatabaseConstants.tripPointCount} INTEGER,
  ${DatabaseConstants.tripIsFavorite} INTEGER NOT NULL DEFAULT 0,
  ${DatabaseConstants.tripNotes} TEXT,
  FOREIGN KEY (${DatabaseConstants.tripVehicleId})
    REFERENCES ${DatabaseConstants.vehiclesTable}(${DatabaseConstants.vehicleId})
    ON DELETE RESTRICT
);
''';

/// The Trips table as it stood at v8, before v9 added
/// [DatabaseConstants.tripTravelMode].
const String tripsTablePreV9 =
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
  FOREIGN KEY (${DatabaseConstants.tripVehicleId})
    REFERENCES ${DatabaseConstants.vehiclesTable}(${DatabaseConstants.vehicleId})
    ON DELETE RESTRICT
);
''';

/// v13 adds a table and alters none, so a v12 fixture builds its Trips table
/// from `TripsTable.createTable` exactly as a fresh install does. There is
/// deliberately no `tripsTablePreV13` constant: pinning a copy that is
/// identical to the live one would be a second thing to keep in step for no
/// benefit, and the moment v14 alters Trips this comment stops being true and
/// a pinned constant becomes necessary.
