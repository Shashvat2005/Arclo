import 'package:car_tracker/database/database_constants.dart';
import 'package:latlong2/latlong.dart';

class LocationPoint {
  /// Unique database ID (null until stored in SQLite)
  final int? id;

  /// ID of the trip this point belongs to
  // final int? tripId;

  /// GPS coordinates
  final double latitude;
  final double longitude;

  /// Altitude above sea level (meters)
  final double altitude;

  /// Instantaneous speed (meters/second)
  final double speed;

  /// Direction of travel in degrees (0° = North)
  final double bearing;

  /// Horizontal GPS accuracy (meters)
  final double accuracy;

  /// Vertical accuracy (meters)
  final double? verticalAccuracy;

  /// Accuracy of the reported speed (meters/second)
  final double? speedAccuracy;

  /// Time when this location was recorded
  final DateTime timestamp;

  /// Whether this point has been filtered out by the location filter
  final int isFiltered;

  const LocationPoint({
    this.id,
    // this.tripId,
    required this.latitude,
    required this.longitude,
    required this.altitude,
    required this.speed,
    required this.bearing,
    required this.accuracy,
    this.verticalAccuracy,
    this.speedAccuracy,
    required this.timestamp,
    this.isFiltered = 0,
  });

  Map<String, dynamic> toMap() {
    return {
      DatabaseConstants.pointId: id,
      // DatabaseConstants.pointTripId: tripId,
      DatabaseConstants.pointLatitude: latitude,
      DatabaseConstants.pointLongitude: longitude,
      DatabaseConstants.pointAltitude: altitude,
      DatabaseConstants.pointSpeed: speed,
      DatabaseConstants.pointBearing: bearing,
      DatabaseConstants.pointAccuracy: accuracy,
      DatabaseConstants.pointVerticalAccuracy: verticalAccuracy,
      DatabaseConstants.pointSpeedAccuracy: speedAccuracy,
      DatabaseConstants.pointTimestamp: timestamp.millisecondsSinceEpoch,
      DatabaseConstants.pointIsFiltered: isFiltered,
    };
  }

  factory LocationPoint.fromMap(Map<String, dynamic> map) {
    return LocationPoint(
      id: map[DatabaseConstants.pointId],
      // tripId: map[DatabaseConstants.pointTripId],
      latitude: map[DatabaseConstants.pointLatitude],
      longitude: map[DatabaseConstants.pointLongitude],
      altitude: map[DatabaseConstants.pointAltitude],
      speed: map[DatabaseConstants.pointSpeed],
      bearing: map[DatabaseConstants.pointBearing],
      accuracy: map[DatabaseConstants.pointAccuracy],
      verticalAccuracy: map[DatabaseConstants.pointVerticalAccuracy],
      speedAccuracy: map[DatabaseConstants.pointSpeedAccuracy],
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        map[DatabaseConstants.pointTimestamp],
      ),
      isFiltered: map[DatabaseConstants.pointIsFiltered],
    );
  }

  LocationPoint copyWith({
    int? id,
    // int? tripId,
    double? latitude,
    double? longitude,
    double? altitude,
    double? speed,
    double? bearing,
    double? accuracy,
    double? verticalAccuracy,
    double? speedAccuracy,
    DateTime? timestamp,
  }) {
    return LocationPoint(
      id: id ?? this.id,
      // tripId: tripId ?? this.tripId,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      altitude: altitude ?? this.altitude,
      speed: speed ?? this.speed,
      bearing: bearing ?? this.bearing,
      accuracy: accuracy ?? this.accuracy,
      verticalAccuracy: verticalAccuracy ?? this.verticalAccuracy,
      speedAccuracy: speedAccuracy ?? this.speedAccuracy,
      timestamp: timestamp ?? this.timestamp,
      isFiltered: isFiltered,
    );
  }

  LatLng get latLng => LatLng(latitude, longitude);
}
