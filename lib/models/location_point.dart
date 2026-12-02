import 'package:car_tracker/database/database_constants.dart';
import 'package:latlong2/latlong.dart';

class LocationPoint {
  /// Unique database ID (null until stored in SQLite)
  final int? id;

  /// ID of the trip this point belongs to
  final int? tripId;

  /// GPS coordinates
  final double latitude;
  final double longitude;

  /// Altitude above sea level (meters)
  final double altitude;

  /// Instantaneous speed (meters/second)
  final double speed;

  /// Direction of travel in degrees (0° = North)
  final double bearing;

  /// The live platform course uncertainty in degrees. Only used for map
  /// orientation, so it is not stored with the trip.
  final double? bearingAccuracy;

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
    this.tripId,
    required this.latitude,
    required this.longitude,
    required this.altitude,
    required this.speed,
    required this.bearing,
    this.bearingAccuracy,
    required this.accuracy,
    this.verticalAccuracy,
    this.speedAccuracy,
    required this.timestamp,
    this.isFiltered = 0,
  });

  Map<String, dynamic> toMap() {
    return {
      DatabaseConstants.pointId: id,
      DatabaseConstants.pointTripId: tripId,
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
      tripId: map[DatabaseConstants.pointTripId],
      latitude: _toDouble(map[DatabaseConstants.pointLatitude]) ?? 0.0,
      longitude: _toDouble(map[DatabaseConstants.pointLongitude]) ?? 0.0,
      altitude: _toDouble(map[DatabaseConstants.pointAltitude]) ?? 0.0,
      speed: _toDouble(map[DatabaseConstants.pointSpeed]) ?? 0.0,
      bearing: _toDouble(map[DatabaseConstants.pointBearing]) ?? 0.0,
      accuracy: _toDouble(map[DatabaseConstants.pointAccuracy]) ?? 0.0,
      verticalAccuracy: _toDouble(map[DatabaseConstants.pointVerticalAccuracy]),
      speedAccuracy: _toDouble(map[DatabaseConstants.pointSpeedAccuracy]),
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        map[DatabaseConstants.pointTimestamp],
      ),
      isFiltered: map[DatabaseConstants.pointIsFiltered] as int,
    );
  }

  static double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    return null;
  }

  LocationPoint copyWith({
    int? id,
    int? tripId,
    double? latitude,
    double? longitude,
    double? altitude,
    double? speed,
    double? bearing,
    double? bearingAccuracy,
    double? accuracy,
    double? verticalAccuracy,
    double? speedAccuracy,
    DateTime? timestamp,
    int? isFiltered,
  }) {
    return LocationPoint(
      id: id ?? this.id,
      tripId: tripId ?? this.tripId,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      altitude: altitude ?? this.altitude,
      speed: speed ?? this.speed,
      bearing: bearing ?? this.bearing,
      bearingAccuracy: bearingAccuracy ?? this.bearingAccuracy,
      accuracy: accuracy ?? this.accuracy,
      verticalAccuracy: verticalAccuracy ?? this.verticalAccuracy,
      speedAccuracy: speedAccuracy ?? this.speedAccuracy,
      timestamp: timestamp ?? this.timestamp,
      isFiltered: isFiltered ?? this.isFiltered,
    );
  }

  /// Whether this fix joined the drawn route.
  ///
  /// Every usable fix is stored now, so this is what separates the route from
  /// the full record of what the sensor reported. Distance, duration and speed
  /// are measured from route points only — the rejected ones are largely the
  /// noise and drift the filter exists to keep out of a measurement.
  bool get isOnRoute => isFiltered == 0;

  LatLng get latLng => LatLng(latitude, longitude);
}

/// Splitting a stored trip into the route and everything else.
extension RoutePointSelection on List<LocationPoint> {
  /// The fixes the filter accepted — the drawn route, and the only points
  /// anything numeric should be computed from.
  List<LocationPoint> get onRoute =>
      where((point) => point.isOnRoute).toList(growable: false);

  /// The fixes the filter rejected. Kept so the user can see what the sensor
  /// actually reported, never used for measurement.
  List<LocationPoint> get offRoute =>
      where((point) => !point.isOnRoute).toList(growable: false);
}
