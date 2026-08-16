import 'package:car_tracker/database/database_constants.dart';
import 'package:latlong2/latlong.dart';

/// A stationary period long enough to count as a stop, as observed while the
/// trip was being recorded.
///
/// Distinct from the stationary time that shows up in a trip's stopped
/// duration: every pause at a light is stopped time, but only a stationary
/// period that outlasts the configured threshold becomes one of these.
class RecordedStop {
  const RecordedStop({
    this.id,
    required this.tripId,
    required this.startTime,
    this.endTime,
    required this.latitude,
    required this.longitude,
    required this.horizontalAccuracy,
    required this.averageAccuracy,
    required this.sampleCount,
  });

  final int? id;
  final int tripId;

  /// When the vehicle became stationary, not when the threshold was crossed.
  final DateTime startTime;

  /// When it started moving again. Null while the stop is still open, which
  /// only happens if recording ended without a clean finish.
  final DateTime? endTime;

  /// Where the vehicle stood: the best-accuracy fix observed during the stop,
  /// which is a better answer than the first or last fix.
  final double latitude;
  final double longitude;

  /// Accuracy of the fix the coordinates came from, in metres.
  final double horizontalAccuracy;

  /// Mean accuracy across every fix seen during the stop, in metres. Says how
  /// confident the whole observation is, not just the chosen coordinate.
  final double averageAccuracy;

  /// Fixes observed during the stop. A stop backed by two fixes deserves less
  /// trust than one backed by two hundred.
  final int sampleCount;

  LatLng get position => LatLng(latitude, longitude);

  /// Derived, never stored: a duration column would be a second copy of
  /// [startTime] and [endTime] that could disagree with them.
  Duration get duration =>
      endTime == null ? Duration.zero : endTime!.difference(startTime);

  bool get isOpen => endTime == null;

  Map<String, dynamic> toMap() {
    return {
      DatabaseConstants.stopId: id,
      DatabaseConstants.stopTripId: tripId,
      DatabaseConstants.stopStartTime: startTime.millisecondsSinceEpoch,
      DatabaseConstants.stopEndTime: endTime?.millisecondsSinceEpoch,
      DatabaseConstants.stopLatitude: latitude,
      DatabaseConstants.stopLongitude: longitude,
      DatabaseConstants.stopAccuracy: horizontalAccuracy,
      DatabaseConstants.stopAverageAccuracy: averageAccuracy,
      DatabaseConstants.stopSampleCount: sampleCount,
    };
  }

  factory RecordedStop.fromMap(Map<String, dynamic> map) {
    return RecordedStop(
      id: map[DatabaseConstants.stopId] as int?,
      tripId: map[DatabaseConstants.stopTripId] as int,
      startTime: DateTime.fromMillisecondsSinceEpoch(
        map[DatabaseConstants.stopStartTime] as int,
      ),
      endTime: map[DatabaseConstants.stopEndTime] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              map[DatabaseConstants.stopEndTime] as int,
            ),
      latitude: (map[DatabaseConstants.stopLatitude] as num).toDouble(),
      longitude: (map[DatabaseConstants.stopLongitude] as num).toDouble(),
      horizontalAccuracy: (map[DatabaseConstants.stopAccuracy] as num)
          .toDouble(),
      averageAccuracy: (map[DatabaseConstants.stopAverageAccuracy] as num)
          .toDouble(),
      sampleCount: map[DatabaseConstants.stopSampleCount] as int,
    );
  }

  RecordedStop copyWith({
    int? id,
    DateTime? endTime,
    double? latitude,
    double? longitude,
    double? horizontalAccuracy,
    double? averageAccuracy,
    int? sampleCount,
  }) {
    return RecordedStop(
      id: id ?? this.id,
      tripId: tripId,
      startTime: startTime,
      endTime: endTime ?? this.endTime,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      horizontalAccuracy: horizontalAccuracy ?? this.horizontalAccuracy,
      averageAccuracy: averageAccuracy ?? this.averageAccuracy,
      sampleCount: sampleCount ?? this.sampleCount,
    );
  }
}
