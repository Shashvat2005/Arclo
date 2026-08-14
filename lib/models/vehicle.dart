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

  /// Optional configured fuel economy, litres per 100 km.
  ///
  /// Purely user-supplied. When null the app has no basis for estimating fuel
  /// use and reports it as unavailable rather than guessing.
  final double? fuelEconomy;

  /// Optional configured fuel price per litre, used only to turn an estimated
  /// litre figure into an estimated cost.
  final double? fuelPricePerLitre;

  const Vehicle({
    this.id,
    required this.name,
    this.fuelEconomy,
    this.fuelPricePerLitre,
  });

  Map<String, dynamic> toMap() {
    return {
      DatabaseConstants.vehicleId: id,
      DatabaseConstants.vehicleName: name,
      DatabaseConstants.vehicleFuelEconomy: fuelEconomy,
      DatabaseConstants.vehicleFuelPrice: fuelPricePerLitre,
    };
  }

  factory Vehicle.fromMap(Map<String, dynamic> map) {
    return Vehicle(
      id: map[DatabaseConstants.vehicleId],
      name: map[DatabaseConstants.vehicleName],
      fuelEconomy: _toDouble(map[DatabaseConstants.vehicleFuelEconomy]),
      fuelPricePerLitre: _toDouble(map[DatabaseConstants.vehicleFuelPrice]),
    );
  }

  static double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    return null;
  }

  /// Pass [clearFuelEconomy]/[clearFuelPrice] to unset a value, since a null
  /// argument otherwise means "leave unchanged".
  Vehicle copyWith({
    int? id,
    String? name,
    double? fuelEconomy,
    double? fuelPricePerLitre,
    bool clearFuelEconomy = false,
    bool clearFuelPrice = false,
  }) {
    return Vehicle(
      id: id ?? this.id,
      name: name ?? this.name,
      fuelEconomy: clearFuelEconomy ? null : (fuelEconomy ?? this.fuelEconomy),
      fuelPricePerLitre: clearFuelPrice
          ? null
          : (fuelPricePerLitre ?? this.fuelPricePerLitre),
    );
  }
}
