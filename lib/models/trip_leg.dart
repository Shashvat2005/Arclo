import 'package:car_tracker/database/database_constants.dart';

enum TravelMode {
  car('Car'),
  train('Train'),
  walk('Walk');

  const TravelMode(this.label);
  final String label;

  static TravelMode? fromName(Object? name) =>
      values.where((mode) => mode.name == name).firstOrNull;
}

class TripLeg {
  const TripLeg({
    required this.mode,
    required this.start,
    this.end,
    this.vehicleId,
  });

  final TravelMode mode;
  final DateTime start;
  final DateTime? end;
  final int? vehicleId;

  Map<String, Object?> toMap(int tripId) => {
    DatabaseConstants.tripSegmentTripId: tripId,
    DatabaseConstants.tripSegmentTravelMode: mode.name,
    DatabaseConstants.tripSegmentStartTime: start.millisecondsSinceEpoch,
    DatabaseConstants.tripSegmentEndTime: end?.millisecondsSinceEpoch,
    DatabaseConstants.tripSegmentVehicleId: vehicleId,
  };

  factory TripLeg.fromMap(Map<String, Object?> row) {
    final mode = TravelMode.fromName(
      row[DatabaseConstants.tripSegmentTravelMode],
    );
    if (mode == null) throw const FormatException('Unknown trip leg mode.');
    final end = row[DatabaseConstants.tripSegmentEndTime] as int?;
    return TripLeg(
      mode: mode,
      start: DateTime.fromMillisecondsSinceEpoch(
        row[DatabaseConstants.tripSegmentStartTime] as int,
      ),
      end: end == null ? null : DateTime.fromMillisecondsSinceEpoch(end),
      vehicleId: row[DatabaseConstants.tripSegmentVehicleId] as int?,
    );
  }
}
