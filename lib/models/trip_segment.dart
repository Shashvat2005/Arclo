import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/database/database_constants.dart';

/// One continuous stretch of a journey recorded under a single travel mode.
///
/// A journey is one trip even when it is a walk, then a metro ride, then a
/// drive. The travel mode belongs here rather than to the trip, because it is
/// a property of *part* of the journey: it decides which filter profile and
/// which stop profile applied while it was active, and nothing else.
///
/// Not a route. The route belongs to the trip and is never divided; a segment
/// only says how a portion of it was interpreted. (The `List<List<LatLng>>`
/// that `lib/core/location/route_segments.dart` produces is a different thing
/// entirely — runs of polyline broken at GPS gaps, never persisted.)
class TripSegment {
  const TripSegment({
    this.id,
    required this.tripId,
    required this.travelMode,
    required this.startTime,
    this.endTime,
  });

  final int? id;
  final int tripId;

  /// How the user said they were travelling. Never inferred: Arclo does not
  /// guess at a mode from speed or geometry, and this column exists precisely
  /// so it does not have to.
  final TravelMode travelMode;

  final DateTime startTime;

  /// When the mode changed, or the trip ended. Null while this is the segment
  /// in progress — or while it is one a killed process left behind, which
  /// recovery resumes rather than closes.
  final DateTime? endTime;

  bool get isOpen => endTime == null;

  /// Derived, never stored: a duration column would be a second copy of
  /// [startTime] and [endTime] that could disagree with them.
  ///
  /// Zero while the segment is open, which is the honest answer — how long it
  /// has run is a question about now, not about the segment.
  Duration get duration =>
      endTime == null ? Duration.zero : endTime!.difference(startTime);

  TripSegment copyWith({
    int? id,
    int? tripId,
    TravelMode? travelMode,
    DateTime? startTime,
    DateTime? endTime,
  }) {
    return TripSegment(
      id: id ?? this.id,
      tripId: tripId ?? this.tripId,
      travelMode: travelMode ?? this.travelMode,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
    );
  }

  /// Closes the segment at [at], never before it began.
  ///
  /// The clamp matters because a trip's times come from GPS timestamps while a
  /// mode change happens on the device clock, and the two can disagree by a
  /// second or two. A segment that ended before it started would make every
  /// duration derived from it negative.
  TripSegment closedAt(DateTime at) =>
      copyWith(endTime: at.isAfter(startTime) ? at : startTime);

  Map<String, dynamic> toMap() {
    return {
      DatabaseConstants.tripSegmentId: id,
      DatabaseConstants.tripSegmentTripId: tripId,
      DatabaseConstants.tripSegmentTravelMode: travelMode.name,
      DatabaseConstants.tripSegmentStartTime:
          startTime.millisecondsSinceEpoch,
      DatabaseConstants.tripSegmentEndTime: endTime?.millisecondsSinceEpoch,
    };
  }

  factory TripSegment.fromMap(Map<String, dynamic> map) {
    final end = map[DatabaseConstants.tripSegmentEndTime] as int?;

    return TripSegment(
      id: map[DatabaseConstants.tripSegmentId] as int?,
      tripId: map[DatabaseConstants.tripSegmentTripId] as int,
      // A stored name this build does not know reads as the default rather
      // than throwing: a row written by a newer version must not make an
      // older one unable to open its own database.
      travelMode: TravelMode.fromName(
        map[DatabaseConstants.tripSegmentTravelMode] as String?,
      ),
      startTime: DateTime.fromMillisecondsSinceEpoch(
        map[DatabaseConstants.tripSegmentStartTime] as int,
      ),
      endTime: end == null ? null : DateTime.fromMillisecondsSinceEpoch(end),
    );
  }

  @override
  String toString() =>
      'TripSegment(trip $tripId, ${travelMode.name}, '
      '$startTime → ${endTime ?? 'open'})';
}
