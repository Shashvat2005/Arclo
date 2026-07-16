import 'package:car_tracker/database/database_constants.dart';

class Vehicle {
  /// Unique vehicle ID
  final int? id;

  /// Display name shown in the app
  /// Example:
  /// - Fortuner
  /// - Honda City
  /// - KTM Duke
  final String name;

  const Vehicle({
    this.id,
    required this.name,
  });

  Map<String, dynamic> toMap() {
    return {
      DatabaseConstants.vehicleId: id,
      DatabaseConstants.vehicleName: name,
    };
  }

  factory Vehicle.fromMap(Map<String, dynamic> map) {
    return Vehicle(
      id: map[DatabaseConstants.vehicleId],
      name: map[DatabaseConstants.vehicleName],
    );
  }
  
  Vehicle copyWith({
    int? id,
    String? name,
  }) {
    return Vehicle(
      id: id ?? this.id,
      name: name ?? this.name,
    );
  }
}