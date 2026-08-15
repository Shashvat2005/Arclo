import 'package:car_tracker/database/database_constants.dart';

/// What the vehicle burns. Stored by enum name.
enum FuelType {
  petrol('Petrol'),
  diesel('Diesel'),
  hybrid('Hybrid'),
  electric('Electric'),
  cng('CNG'),
  lpg('LPG');

  const FuelType(this.label);
  final String label;

  /// Electric vehicles have no litre-based consumption, so fuel estimates are
  /// suppressed for them rather than reported in the wrong unit.
  bool get usesLiquidFuel => this != FuelType.electric;
}

enum Transmission {
  manual('Manual'),
  automatic('Automatic'),
  cvt('CVT'),
  dct('Dual-clutch');

  const Transmission(this.label);
  final String label;
}

enum DriveType {
  fwd('FWD'),
  rwd('RWD'),
  awd('AWD'),
  fourWd('4WD');

  const DriveType(this.label);
  final String label;
}

/// How fuel economy is shown to the user.
///
/// Storage is always litres per 100 km; this only controls presentation and
/// input, so an existing stored value never changes meaning.
enum FuelEconomyUnit {
  litresPer100km('L/100 km'),
  kmPerLitre('km/L');

  const FuelEconomyUnit(this.label);
  final String label;
}

/// Parses an enum by name, returning null for unknown or missing values so a
/// row written by a newer build cannot break an older one.
T? _enumByName<T extends Enum>(List<T> values, Object? raw) {
  if (raw is! String || raw.isEmpty) return null;
  for (final value in values) {
    if (value.name == raw) return value;
  }
  return null;
}

class Vehicle {
  /// Unique vehicle ID
  final int? id;

  /// Display name shown in the app
  /// Example:
  /// - Fortuner
  /// - Honda City
  /// - KTM Duke
  final String name;

  // ---------------------------------------------------------------------------
  // Identity
  // ---------------------------------------------------------------------------

  final String? make;
  final String? model;
  final String? variant;
  final int? modelYear;
  final String? registration;
  final String? color;

  // ---------------------------------------------------------------------------
  // Specifications
  // ---------------------------------------------------------------------------

  final FuelType? fuelType;
  final Transmission? transmission;
  final DriveType? driveType;

  // ---------------------------------------------------------------------------
  // Fuel & efficiency
  // ---------------------------------------------------------------------------

  /// Optional configured fuel economy, **always litres per 100 km**.
  ///
  /// Purely user-supplied. When null the app has no basis for estimating fuel
  /// use and reports it as unavailable rather than guessing.
  final double? fuelEconomy;

  /// Preferred display unit for [fuelEconomy]. Presentation only.
  final FuelEconomyUnit fuelEconomyUnit;

  /// Litres.
  final double? tankCapacity;

  /// Optional configured fuel price per litre, used only to turn an estimated
  /// litre figure into an estimated cost.
  final double? fuelPricePerLitre;

  // ---------------------------------------------------------------------------
  // Odometer
  // ---------------------------------------------------------------------------

  /// Kilometres shown on the dashboard, as last entered by the user.
  ///
  /// Context only. Trip distances always come from GPS; this is never
  /// substituted for a recorded distance.
  final double? odometer;

  // ---------------------------------------------------------------------------
  // Preferences
  // ---------------------------------------------------------------------------

  /// Pre-selected when starting a trip. At most one vehicle holds this;
  /// uniqueness is enforced by the DAO, not by the caller.
  final bool isDefault;

  const Vehicle({
    this.id,
    required this.name,
    this.make,
    this.model,
    this.variant,
    this.modelYear,
    this.registration,
    this.color,
    this.fuelType,
    this.transmission,
    this.driveType,
    this.fuelEconomy,
    this.fuelEconomyUnit = FuelEconomyUnit.litresPer100km,
    this.tankCapacity,
    this.fuelPricePerLitre,
    this.odometer,
    this.isDefault = false,
  });

  /// "2021 Toyota Fortuner 2.8 GR-S", skipping whatever is unset.
  String get descriptor {
    final parts = <String>[
      if (modelYear != null) '$modelYear',
      if ((make ?? '').trim().isNotEmpty) make!.trim(),
      if ((model ?? '').trim().isNotEmpty) model!.trim(),
      if ((variant ?? '').trim().isNotEmpty) variant!.trim(),
    ];
    return parts.join(' ');
  }

  bool get hasDescriptor => descriptor.isNotEmpty;

  /// [fuelEconomy] converted into [fuelEconomyUnit] for display.
  double? get displayFuelEconomy =>
      convertEconomyFromStorage(fuelEconomy, fuelEconomyUnit);

  /// L/100 km -> the chosen display unit.
  static double? convertEconomyFromStorage(
    double? litresPer100km,
    FuelEconomyUnit unit,
  ) {
    if (litresPer100km == null ||
        !litresPer100km.isFinite ||
        litresPer100km <= 0) {
      return null;
    }
    return switch (unit) {
      FuelEconomyUnit.litresPer100km => litresPer100km,
      FuelEconomyUnit.kmPerLitre => 100.0 / litresPer100km,
    };
  }

  /// The chosen display unit -> L/100 km for storage.
  static double? convertEconomyToStorage(
    double? value,
    FuelEconomyUnit unit,
  ) {
    if (value == null || !value.isFinite || value <= 0) return null;
    return switch (unit) {
      FuelEconomyUnit.litresPer100km => value,
      FuelEconomyUnit.kmPerLitre => 100.0 / value,
    };
  }

  Map<String, dynamic> toMap() {
    return {
      DatabaseConstants.vehicleId: id,
      DatabaseConstants.vehicleName: name,
      DatabaseConstants.vehicleFuelEconomy: fuelEconomy,
      DatabaseConstants.vehicleFuelPrice: fuelPricePerLitre,
      DatabaseConstants.vehicleMake: make,
      DatabaseConstants.vehicleModel: model,
      DatabaseConstants.vehicleVariant: variant,
      DatabaseConstants.vehicleModelYear: modelYear,
      DatabaseConstants.vehicleRegistration: registration,
      DatabaseConstants.vehicleColor: color,
      DatabaseConstants.vehicleFuelType: fuelType?.name,
      DatabaseConstants.vehicleTransmission: transmission?.name,
      DatabaseConstants.vehicleDriveType: driveType?.name,
      DatabaseConstants.vehicleFuelEconomyUnit: fuelEconomyUnit.name,
      DatabaseConstants.vehicleTankCapacity: tankCapacity,
      DatabaseConstants.vehicleOdometer: odometer,
      DatabaseConstants.vehicleIsDefault: isDefault ? 1 : 0,
    };
  }

  factory Vehicle.fromMap(Map<String, dynamic> map) {
    return Vehicle(
      id: map[DatabaseConstants.vehicleId],
      name: map[DatabaseConstants.vehicleName],
      fuelEconomy: _toDouble(map[DatabaseConstants.vehicleFuelEconomy]),
      fuelPricePerLitre: _toDouble(map[DatabaseConstants.vehicleFuelPrice]),
      make: map[DatabaseConstants.vehicleMake] as String?,
      model: map[DatabaseConstants.vehicleModel] as String?,
      variant: map[DatabaseConstants.vehicleVariant] as String?,
      modelYear: map[DatabaseConstants.vehicleModelYear] as int?,
      registration: map[DatabaseConstants.vehicleRegistration] as String?,
      color: map[DatabaseConstants.vehicleColor] as String?,
      fuelType: _enumByName(
        FuelType.values,
        map[DatabaseConstants.vehicleFuelType],
      ),
      transmission: _enumByName(
        Transmission.values,
        map[DatabaseConstants.vehicleTransmission],
      ),
      driveType: _enumByName(
        DriveType.values,
        map[DatabaseConstants.vehicleDriveType],
      ),
      // Rows written before v5 have no unit; L/100 km is the value they were
      // always stored in.
      fuelEconomyUnit:
          _enumByName(
            FuelEconomyUnit.values,
            map[DatabaseConstants.vehicleFuelEconomyUnit],
          ) ??
          FuelEconomyUnit.litresPer100km,
      tankCapacity: _toDouble(map[DatabaseConstants.vehicleTankCapacity]),
      odometer: _toDouble(map[DatabaseConstants.vehicleOdometer]),
      isDefault: (map[DatabaseConstants.vehicleIsDefault] as int? ?? 0) == 1,
    );
  }

  static double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    return null;
  }

  /// Nullable fields need explicit clear flags, since a null argument means
  /// "leave unchanged".
  Vehicle copyWith({
    int? id,
    String? name,
    String? make,
    String? model,
    String? variant,
    int? modelYear,
    String? registration,
    String? color,
    FuelType? fuelType,
    Transmission? transmission,
    DriveType? driveType,
    double? fuelEconomy,
    FuelEconomyUnit? fuelEconomyUnit,
    double? tankCapacity,
    double? fuelPricePerLitre,
    double? odometer,
    bool? isDefault,
    bool clearFuelEconomy = false,
    bool clearFuelPrice = false,
    bool clearTankCapacity = false,
    bool clearOdometer = false,
  }) {
    return Vehicle(
      id: id ?? this.id,
      name: name ?? this.name,
      make: make ?? this.make,
      model: model ?? this.model,
      variant: variant ?? this.variant,
      modelYear: modelYear ?? this.modelYear,
      registration: registration ?? this.registration,
      color: color ?? this.color,
      fuelType: fuelType ?? this.fuelType,
      transmission: transmission ?? this.transmission,
      driveType: driveType ?? this.driveType,
      fuelEconomy: clearFuelEconomy ? null : (fuelEconomy ?? this.fuelEconomy),
      fuelEconomyUnit: fuelEconomyUnit ?? this.fuelEconomyUnit,
      tankCapacity: clearTankCapacity
          ? null
          : (tankCapacity ?? this.tankCapacity),
      fuelPricePerLitre: clearFuelPrice
          ? null
          : (fuelPricePerLitre ?? this.fuelPricePerLitre),
      odometer: clearOdometer ? null : (odometer ?? this.odometer),
      isDefault: isDefault ?? this.isDefault,
    );
  }
}
