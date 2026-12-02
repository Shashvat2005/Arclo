class DatabaseConstants {
  DatabaseConstants._();

  // Database
  static const String databaseName = "car_tracker.db";
  static const int databaseVersion = 16;

  // ===========================
  // Table Names
  // ===========================

  static const String tripsTable = "Trips";
  static const String vehiclesTable = "Vehicles";
  static const String locationPointsTable = "LocationPoints";
  static const String appSettingsTable = "AppSettings";
  static const String stopsTable = "Stops";

  /// One continuous period of a journey recorded under a single travel mode.
  ///
  /// Not to be confused with the *route* segments in
  /// `lib/core/location/route_segments.dart`, which are runs of polyline
  /// broken at GPS gaps and are never persisted.
  static const String tripSegmentsTable = "TripSegments";
  static const String collectionsTable = "Collections";

  /// Join table. Kept many-to-many from the start so a trip can sit in several
  /// collections without a schema change later.
  static const String tripCollectionsTable = "TripCollections";

  /// One row per refuelling event.
  static const String fuelEntriesTable = "VehicleFuelEntries";

  /// Append-only odometer history. Vehicles keep their latest reading in
  /// [vehicleOdometer]; this table records how it got there.
  static const String odometerReadingsTable = "VehicleOdometerReadings";

  // ===========================
  // Trips Columns
  // ===========================

  static const String tripId = "id";
  static const String tripName = "name";
  static const String tripVehicleId = "vehicleId";

  static const String tripStartTime = "startTime";
  static const String tripEndTime = "endTime";
  static const String tripCreatedAt = "createdAt";

  static const String tripStartLatitude = "startLatitude";
  static const String tripStartLongitude = "startLongitude";

  static const String tripEndLatitude = "endLatitude";
  static const String tripEndLongitude = "endLongitude";

  static const String tripTotalDistance = "totalDistance";

  static const String tripTotalDuration = "totalDuration";
  static const String tripMovingDuration = "movingDuration";
  static const String tripStopDuration = "stopDuration";
  static const String tripPausedDuration = "pausedDuration";

  static const String tripAverageSpeed = "averageSpeed";
  static const String tripMovingAverageSpeed = "movingAverageSpeed";
  static const String tripMaxSpeed = "maxSpeed";

  static const String tripMaxElevation = "maxElevation";
  static const String tripMinElevation = "minElevation";

  static const String tripPointCount = "pointCount";

  /// Fixes the recorder saw, including those the filter kept out of the route.
  /// [tripPointCount] counts only the stored route points, so the two together
  /// give an honest retention figure.
  static const String tripObservedPointCount = "observedPointCount";
  static const String tripSavedRoute = "savedRoute";

  /// 0 or 1. Not null with a default so pre-existing rows migrate cleanly.
  static const String tripIsFavorite = "isFavorite";

  /// Free-form user note. Nullable.
  static const String tripNotes = "notes";

  /// How the user was travelling. Null on trips recorded before v9,
  /// which is not the same fact as a trip explicitly recorded as a drive.
  static const String tripTravelMode = "travelMode";

  /// v12. How the trip was recorded, and what it was navigating to.
  ///
  /// Metadata only: never the routing response, and never the planned
  /// geometry. The recorded GPS track is already the record of where the
  /// vehicle went; storing the plan's shape beside it would double the rows
  /// to say something different.
  static const String tripType = "tripType";
  static const String tripDestinationLatitude = "destinationLatitude";
  static const String tripDestinationLongitude = "destinationLongitude";
  static const String tripDestinationName = "destinationName";
  static const String tripPlannedDistance = "plannedDistance";
  static const String tripPlannedDuration = "plannedDuration";
  static const String tripFinalPlannedDistance = "finalPlannedDistance";
  static const String tripFinalPlannedDuration = "finalPlannedDuration";
  static const String tripRerouteCount = "rerouteCount";

  // ---------------------------------------------------------------------------
  // Offline maps
  //
  // Metadata and a path only. The archives themselves stay on the filesystem:
  // a multi-gigabyte map has no business inside the app's database.
  // ---------------------------------------------------------------------------

  static const String offlineMapsTable = "OfflineMaps";

  static const String offlineMapId = "id";
  static const String offlineMapName = "name";
  static const String offlineMapFormat = "format";
  static const String offlineMapOrigin = "origin";
  static const String offlineMapPath = "path";
  static const String offlineMapSizeBytes = "sizeBytes";
  static const String offlineMapCreatedAt = "createdAt";
  static const String offlineMapBounds = "bounds";
  static const String offlineMapMinZoom = "minZoom";
  static const String offlineMapMaxZoom = "maxZoom";
  static const String offlineMapTileFormat = "tileFormat";
  static const String offlineMapSource = "source";
  static const String offlineMapStatus = "status";

  /// v11. Raster or vector, which schema, and the chosen style.
  static const String offlineMapContent = "content";
  static const String offlineMapSchema = "schema";
  static const String offlineMapStyleId = "styleId";

  /// A user-supplied style document. Kilobytes of JSON, not map data — the
  /// rule against putting maps in SQLite is about the archives, not this.
  static const String offlineMapStyleJson = "styleJson";

  // ===========================
  // Collections Columns
  // ===========================

  static const String collectionId = "id";
  static const String collectionName = "name";
  static const String collectionCreatedAt = "createdAt";
  static const String collectionUpdatedAt = "updatedAt";

  // ===========================
  // TripCollections Columns
  // ===========================

  static const String tripCollectionTripId = "tripId";
  static const String tripCollectionCollectionId = "collectionId";

  // ===========================
  // Vehicles Columns
  // ===========================

  static const String vehicleId = "id";
  static const String vehicleName = "name";

  /// Optional, user-configured. Litres per 100 km.
  static const String vehicleFuelEconomy = "fuelEconomy";

  /// Optional, user-configured. Currency units per litre.
  static const String vehicleFuelPrice = "fuelPricePerLitre";

  // Identity
  static const String vehicleMake = "make";
  static const String vehicleModel = "model";
  static const String vehicleVariant = "variant";
  static const String vehicleModelYear = "modelYear";
  static const String vehicleRegistration = "registration";
  static const String vehicleColor = "color";

  // Specifications. Stored as enum names so the values stay readable in the
  // database and unknown values degrade to null rather than corrupting a row.
  static const String vehicleFuelType = "fuelType";
  static const String vehicleTransmission = "transmission";
  static const String vehicleDriveType = "driveType";

  /// Display unit only. [vehicleFuelEconomy] is always stored as L/100 km.
  static const String vehicleFuelEconomyUnit = "fuelEconomyUnit";

  /// Litres.
  static const String vehicleTankCapacity = "tankCapacity";

  /// Kilometres. Optional context; never used for trip distance.
  static const String vehicleOdometer = "odometer";

  /// 0 or 1. Uniqueness is enforced in the DAO transaction, not the schema.
  static const String vehicleIsDefault = "isDefault";

  // ===========================
  // Fuel Entry Columns
  // ===========================

  static const String fuelEntryId = "id";
  static const String fuelEntryVehicleId = "vehicleId";
  static const String fuelEntryRecordedAt = "recordedAt";

  /// Kilometres on the dash at the time of the fill.
  static const String fuelEntryOdometer = "odometer";

  /// Litres dispensed.
  static const String fuelEntryLitres = "litres";

  /// Optional. Currency units per litre.
  static const String fuelEntryPricePerLitre = "pricePerLitre";

  /// Optional. Stored when supplied or derived, so a future manual-total
  /// feature can override the derived figure without losing it.
  static const String fuelEntryTotalCost = "totalCost";

  /// 0 or 1. Needed later to compute real economy between full fills.
  static const String fuelEntryIsFullTank = "isFullTank";

  // ===========================
  // Odometer Reading Columns
  // ===========================

  static const String odometerReadingId = "id";
  static const String odometerReadingVehicleId = "vehicleId";
  static const String odometerReadingValue = "reading";
  static const String odometerReadingRecordedAt = "recordedAt";

  /// Enum name: manual or fuelFill.
  static const String odometerReadingSource = "source";

  // ===========================
  // Location Point Columns
  // ===========================

  // ===========================
  // Stops Columns
  // ===========================

  static const String stopId = "id";
  static const String stopTripId = "tripId";
  static const String stopStartTime = "startTime";
  static const String stopEndTime = "endTime";
  static const String stopLatitude = "latitude";
  static const String stopLongitude = "longitude";
  static const String stopAccuracy = "horizontalAccuracy";
  static const String stopAverageAccuracy = "averageAccuracy";
  static const String stopSampleCount = "sampleCount";

  // ===========================
  // Trip Segment Columns
  // ===========================

  static const String tripSegmentId = "id";
  static const String tripSegmentTripId = "tripId";
  static const String tripSegmentTravelMode = "travelMode";
  static const String tripSegmentStartTime = "startTime";
  static const String tripSegmentEndTime = "endTime";
  static const String tripSegmentVehicleId = "vehicleId";

  // ===========================
  // Location Point Columns
  // ===========================

  static const String pointId = "id";
  static const String pointTripId = "tripId";

  static const String pointLatitude = "latitude";
  static const String pointLongitude = "longitude";

  static const String pointAltitude = "altitude";

  static const String pointSpeed = "speed";
  static const String pointBearing = "bearing";

  static const String pointAccuracy = "accuracy";
  static const String pointVerticalAccuracy = "verticalAccuracy";
  static const String pointSpeedAccuracy = "speedAccuracy";

  static const String pointTimestamp = "timestamp";

  static const String pointIsFiltered = "isFiltered";
}
