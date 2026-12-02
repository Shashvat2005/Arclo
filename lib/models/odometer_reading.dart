import 'package:car_tracker/database/database_constants.dart';

/// Where an odometer reading came from.
///
/// Stored by enum name, matching how the vehicle spec enums are persisted.
enum OdometerSource {
  /// The user typed it into the vehicle editor.
  manual('Manual'),

  /// Captured alongside a refuelling entry.
  fuelFill('Fuel'),

  /// An explicit replacement for a mistaken current reading.
  correction('Correction');

  const OdometerSource(this.label);

  final String label;
}

/// One point in a vehicle's odometer history.
///
/// The table is append-only: a correction adds a row rather than rewriting an
/// existing one, so the history stays auditable.
class OdometerReading {
  const OdometerReading({
    this.id,
    required this.vehicleId,
    required this.reading,
    required this.recordedAt,
    required this.source,
  });

  final int? id;
  final int vehicleId;

  /// Kilometres.
  final double reading;

  final DateTime recordedAt;
  final OdometerSource source;

  Map<String, dynamic> toMap() {
    return {
      DatabaseConstants.odometerReadingId: id,
      DatabaseConstants.odometerReadingVehicleId: vehicleId,
      DatabaseConstants.odometerReadingValue: reading,
      DatabaseConstants.odometerReadingRecordedAt:
          recordedAt.millisecondsSinceEpoch,
      DatabaseConstants.odometerReadingSource: source.name,
    };
  }

  factory OdometerReading.fromMap(Map<String, dynamic> map) {
    return OdometerReading(
      id: map[DatabaseConstants.odometerReadingId] as int?,
      vehicleId: map[DatabaseConstants.odometerReadingVehicleId] as int,
      reading: _toDouble(map[DatabaseConstants.odometerReadingValue]) ?? 0,
      recordedAt: DateTime.fromMillisecondsSinceEpoch(
        map[DatabaseConstants.odometerReadingRecordedAt] as int,
      ),
      // An unrecognised source degrades to manual rather than failing the row.
      source: _sourceByName(map[DatabaseConstants.odometerReadingSource]),
    );
  }

  static OdometerSource _sourceByName(Object? raw) {
    if (raw is String) {
      for (final value in OdometerSource.values) {
        if (value.name == raw) return value;
      }
    }
    return OdometerSource.manual;
  }

  static double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    return null;
  }
}
