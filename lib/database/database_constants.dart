class DatabaseConstants {
  DatabaseConstants._();

  // Database
  static const String databaseName = "car_tracker.db";
  static const int databaseVersion = 3;

  // ===========================
  // Table Names
  // ===========================

  static const String tripsTable = "Trips";
  static const String vehiclesTable = "Vehicles";
  static const String locationPointsTable = "LocationPoints";
  static const String appSettingsTable = "AppSettings";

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

  // ===========================
  // Vehicles Columns
  // ===========================

  static const String vehicleId = "id";
  static const String vehicleName = "name";

  /// Optional, user-configured. Litres per 100 km.
  static const String vehicleFuelEconomy = "fuelEconomy";

  /// Optional, user-configured. Currency units per litre.
  static const String vehicleFuelPrice = "fuelPricePerLitre";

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
