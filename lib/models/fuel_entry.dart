import 'package:car_tracker/database/database_constants.dart';

/// One refuelling event.
///
/// This is **recorded** data, entered by the user, as distinct from the
/// estimates derived from a vehicle's configured fuel economy.
class FuelEntry {
  const FuelEntry({
    this.id,
    required this.vehicleId,
    required this.recordedAt,
    required this.odometer,
    required this.litres,
    this.pricePerLitre,
    this.totalCost,
    this.isFullTank = false,
  });

  final int? id;
  final int vehicleId;

  final DateTime recordedAt;

  /// Kilometres on the dash at the time of the fill.
  final double odometer;

  /// Litres dispensed. Always greater than zero.
  final double litres;

  /// Currency units per litre. Null when the user did not record it.
  final double? pricePerLitre;

  /// Stored cost.
  ///
  /// Normally derived from litres × price at save time. Held as its own column
  /// so a future manually-entered total can override the derived figure
  /// without the two being confused.
  final double? totalCost;

  /// Whether the tank was filled to full.
  ///
  /// Needed later to compute real economy over the distance between two full
  /// fills; nothing depends on it yet.
  final bool isFullTank;

  /// The cost to display: what was stored, else what the price implies.
  double? get effectiveTotalCost {
    if (totalCost != null && totalCost!.isFinite) return totalCost;

    final price = pricePerLitre;
    if (price == null || !price.isFinite) return null;
    return litres * price;
  }

  /// Cost per litre to display, derived when only a total was stored.
  double? get effectivePricePerLitre {
    if (pricePerLitre != null && pricePerLitre!.isFinite) {
      return pricePerLitre;
    }

    final total = totalCost;
    if (total == null || !total.isFinite || litres <= 0) return null;
    return total / litres;
  }

  Map<String, dynamic> toMap() {
    return {
      DatabaseConstants.fuelEntryId: id,
      DatabaseConstants.fuelEntryVehicleId: vehicleId,
      DatabaseConstants.fuelEntryRecordedAt: recordedAt.millisecondsSinceEpoch,
      DatabaseConstants.fuelEntryOdometer: odometer,
      DatabaseConstants.fuelEntryLitres: litres,
      DatabaseConstants.fuelEntryPricePerLitre: pricePerLitre,
      DatabaseConstants.fuelEntryTotalCost: totalCost,
      DatabaseConstants.fuelEntryIsFullTank: isFullTank ? 1 : 0,
    };
  }

  factory FuelEntry.fromMap(Map<String, dynamic> map) {
    return FuelEntry(
      id: map[DatabaseConstants.fuelEntryId] as int?,
      vehicleId: map[DatabaseConstants.fuelEntryVehicleId] as int,
      recordedAt: DateTime.fromMillisecondsSinceEpoch(
        map[DatabaseConstants.fuelEntryRecordedAt] as int,
      ),
      odometer: _toDouble(map[DatabaseConstants.fuelEntryOdometer]) ?? 0,
      litres: _toDouble(map[DatabaseConstants.fuelEntryLitres]) ?? 0,
      pricePerLitre: _toDouble(map[DatabaseConstants.fuelEntryPricePerLitre]),
      totalCost: _toDouble(map[DatabaseConstants.fuelEntryTotalCost]),
      isFullTank:
          (map[DatabaseConstants.fuelEntryIsFullTank] as int? ?? 0) == 1,
    );
  }

  static double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    return null;
  }

  FuelEntry copyWith({
    int? id,
    int? vehicleId,
    DateTime? recordedAt,
    double? odometer,
    double? litres,
    double? pricePerLitre,
    double? totalCost,
    bool? isFullTank,
  }) {
    return FuelEntry(
      id: id ?? this.id,
      vehicleId: vehicleId ?? this.vehicleId,
      recordedAt: recordedAt ?? this.recordedAt,
      odometer: odometer ?? this.odometer,
      litres: litres ?? this.litres,
      pricePerLitre: pricePerLitre ?? this.pricePerLitre,
      totalCost: totalCost ?? this.totalCost,
      isFullTank: isFullTank ?? this.isFullTank,
    );
  }
}
