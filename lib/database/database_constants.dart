class DatabaseConstants {
  DatabaseConstants._();

  // Database
  static const String databaseName = "car_tracker.db";
  static const int databaseVersion = 5;

  // ===========================
  // Table Names
  // ===========================

  static const String tripsTable = "Trips";
  static const String vehiclesTable = "Vehicles";
  static const String locationPointsTable = "LocationPoints";
  static const String appSettingsTable = "AppSettings";
  static const String collectionsTable = "Collections";

  /// Join table. Kept many-to-many from the start so a trip can sit in several
  /// collections without a schema change later.
  static const String tripCollectionsTable = "TripCollections";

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

  static const String tripAverageSpeed = "averageSpeed";
  static const String tripMovingAverageSpeed = "movingAverageSpeed";
  static const String tripMaxSpeed = "maxSpeed";

  static const String tripMaxElevation = "maxElevation";
  static const String tripMinElevation = "minElevation";

  static const String tripPointCount = "pointCount";

  /// 0 or 1. Not null with a default so pre-existing rows migrate cleanly.
  static const String tripIsFavorite = "isFavorite";

  /// Free-form user note. Nullable.
  static const String tripNotes = "notes";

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
