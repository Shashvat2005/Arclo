import 'dart:math' as math;

import 'package:car_tracker/core/location/location_quality.dart';
import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/recorded_stop.dart';

/// What the detector wants done with the persisted stop after a fix.
enum StopEventKind {
  /// A stop crossed the threshold and should be written.
  opened,

  /// An open stop grew: its coordinates, accuracy, or sample count changed.
  updated,

  /// The vehicle moved again and the stop should be closed.
  closed,
}

class StopEvent {
  const StopEvent({required this.kind, required this.stop});

  final StopEventKind kind;

  /// The stop as it now stands. Carries no id — the caller owns persistence.
  final RecordedStop stop;
}

/// Turns a stream of fixes into stops.
///
/// A stationary period is not a stop. The vehicle has to stand still for
/// longer than [minimumStopDuration] before one is recorded, so waiting at a
/// light never becomes a stop while parking does. Either way the stationary
/// time is part of the trip's stopped duration, which is derived from the
/// total and the moving time and does not depend on this class at all.
///
/// Deliberately conservative: a stop the driver never made is worse than a
/// short one that went unrecorded, so a candidate is only opened from fixes
/// the app can defend, and any sign of movement cancels it.
class StopDetector {
  StopDetector({
    required this.tripId,
    this.minimumStopDuration = defaultMinimumStopDuration,
    this.stationarySpeed = defaultStationarySpeed,
    this.movingSpeed = defaultMovingSpeed,
    this.minimumDriftTolerance = defaultMinimumDriftTolerance,
  });

  /// The same detector, configured for how the user is travelling.
  ///
  /// [minimumStopDuration] is passed through untouched on purpose: that is the
  /// user's Automatic Stops setting, and a travel mode has no business
  /// overriding it. The mode only changes what counts as standing still, not
  /// how long standing still has to last.
  factory StopDetector.forTravel({
    required int tripId,
    required TravelProfile profile,
    Duration minimumStopDuration = defaultMinimumStopDuration,
  }) {
    return StopDetector(
      tripId: tripId,
      minimumStopDuration: minimumStopDuration,
      stationarySpeed: profile.stationarySpeed,
      movingSpeed: profile.movingSpeed,
      minimumDriftTolerance: profile.minimumDriftTolerance,
    );
  }

  /// Threshold before a stationary period is recorded, unless the user has
  /// chosen otherwise in Settings.
  static const Duration defaultMinimumStopDuration = Duration(minutes: 2);

  /// Bounds offered in Settings. Below the floor, traffic lights would become
  /// stops; the ceiling is where a threshold stops being a useful distinction.
  static const Duration minimumConfigurable = Duration(seconds: 30);
  static const Duration maximumConfigurable = Duration(hours: 1);

  /// At or below this speed the vehicle counts as standing still (m/s).
  /// Matches the threshold the analyzer uses to classify moving time.
  static const double defaultStationarySpeed = 0.5;

  /// Above this speed the vehicle is definitely moving, and any candidate is
  /// abandoned. The gap between the two leaves a dead band so a jittery speed
  /// reading around the threshold cannot flap the state.
  static const double defaultMovingSpeed = 1.5;

  /// A candidate survives drift within its own uncertainty. Beyond this many
  /// times the accuracy radius, the vehicle has genuinely moved.
  static const double driftToleranceFactor = 1.5;

  /// Even with a very accurate fix, allow at least this much wander (metres)
  /// before calling it movement.
  static const double defaultMinimumDriftTolerance = 15;

  final int tripId;
  final Duration minimumStopDuration;

  /// Mode-dependent, because standing still is not the same speed on foot as
  /// it is in a car. Defaults preserve the driving behaviour exactly.
  ///
  /// Not final: the user can change travel mode part-way through a journey,
  /// and the detector has to follow them without losing what it has seen. See
  /// [reconfigure].
  double stationarySpeed;
  double movingSpeed;
  double minimumDriftTolerance;

  /// Judges subsequent fixes by a different travel profile.
  ///
  /// Everything the detector has observed is kept: the candidate's start time,
  /// its anchor, its accumulated samples, and whether it has already been
  /// written as a stop. Only the thresholds applied to *later* fixes change.
  ///
  /// That is what makes a mode change neither create nor destroy a stop. A
  /// user standing on a platform when they switch from Walking to Train really
  /// has been standing there since before they tapped, and the candidate says
  /// so; resetting would restart the clock and lose a stop they genuinely
  /// made. Discarding a *confirmed* stop would be worse still — it is already
  /// written, and the detector that owns closing it is this one, so a fresh
  /// instance would leave it open until the trip ended.
  ///
  /// [minimumStopDuration] is untouched, here as everywhere: that is the
  /// user's Automatic Stops setting, and a travel mode has never had the right
  /// to overrule it.
  void reconfigure(TravelProfile profile) {
    stationarySpeed = profile.stationarySpeed;
    movingSpeed = profile.movingSpeed;
    minimumDriftTolerance = profile.minimumDriftTolerance;
  }

  DateTime? _candidateStart;
  double? _anchorLatitude;
  double? _anchorLongitude;

  /// Best (lowest) accuracy seen during the candidate, and where it was.
  double _bestAccuracy = double.infinity;
  double _bestLatitude = 0;
  double _bestLongitude = 0;

  double _accuracySum = 0;
  int _sampleCount = 0;

  DateTime? _lastFixTime;

  /// True once the candidate has been written as a stop.
  bool _confirmed = false;

  /// Whether a confirmed stop is currently open.
  bool get hasOpenStop => _confirmed;

  /// Whether a stationary period is being watched but has not yet qualified.
  bool get hasCandidate => _candidateStart != null && !_confirmed;

  /// Feeds one fix through the detector.
  ///
  /// Returns the event the caller should persist, or null when nothing
  /// changed. Every fix should be offered, including the ones the route
  /// filter rejected: those are usually the only fixes there are while the
  /// vehicle is standing still.
  StopEvent? observe(LocationPoint point, {LocationAssessment? assessment}) {
    final graded = assessment ?? LocationQualityRating.assess(point);

    // A fix the app cannot trust neither opens a stop nor ends one. Holding
    // the current state is the conservative choice: a tunnel should not
    // invent a stop, and it should not cut one short either.
    if (!graded.quality.isDependable) return null;

    // Ignore fixes that arrive out of order.
    final last = _lastFixTime;
    if (last != null && !point.timestamp.isAfter(last)) return null;
    _lastFixTime = point.timestamp;

    if (_isMoving(point, graded)) return _cancelOrClose(point);

    if (!_isStationary(point, graded)) {
      // Neither clearly moving nor clearly still — the dead band. Leave the
      // state alone rather than guessing.
      return null;
    }

    if (_candidateStart == null) {
      _beginCandidate(point);
      return null;
    }

    // Drifting away from where the candidate began means the vehicle is
    // creeping, not parked.
    if (_hasDriftedAway(point)) return _cancelOrClose(point);

    _accumulate(point);

    final stationaryFor = point.timestamp.difference(_candidateStart!);
    if (!_confirmed && stationaryFor >= minimumStopDuration) {
      _confirmed = true;
      return StopEvent(kind: StopEventKind.opened, stop: _snapshot(point));
    }

    if (_confirmed) {
      return StopEvent(kind: StopEventKind.updated, stop: _snapshot(point));
    }

    return null;
  }

  /// Closes any open stop, e.g. because the trip is finishing.
  ///
  /// Returns null when no stop was open; an unconfirmed candidate is simply
  /// discarded, because it never became a stop.
  StopEvent? finish(DateTime at) {
    if (!_confirmed) {
      _reset();
      return null;
    }

    final end = at.isAfter(_candidateStart!) ? at : _candidateStart!;
    final stop = _snapshot(null, endTime: end);
    _reset();
    return StopEvent(kind: StopEventKind.closed, stop: stop);
  }

  // ───────────────────────────────────────────────────────────────

  bool _isMoving(LocationPoint point, LocationAssessment graded) {
    if (!graded.hasUsableSpeed) return false;
    return point.speed > movingSpeed;
  }

  bool _isStationary(LocationPoint point, LocationAssessment graded) {
    // Without a usable speed reading the app will not claim the vehicle is
    // parked. Core Location reports a negative speed when it does not know.
    if (!graded.hasUsableSpeed) return false;
    return point.speed <= stationarySpeed;
  }

  bool _hasDriftedAway(LocationPoint point) {
    final anchorLat = _anchorLatitude;
    final anchorLon = _anchorLongitude;
    if (anchorLat == null || anchorLon == null) return false;

    final tolerance = math.max(
      minimumDriftTolerance,
      point.accuracy * driftToleranceFactor,
    );

    return _metresBetween(
          anchorLat,
          anchorLon,
          point.latitude,
          point.longitude,
        ) >
        tolerance;
  }

  void _beginCandidate(LocationPoint point) {
    _candidateStart = point.timestamp;
    _anchorLatitude = point.latitude;
    _anchorLongitude = point.longitude;
    _bestAccuracy = double.infinity;
    _accuracySum = 0;
    _sampleCount = 0;
    _confirmed = false;
    _accumulate(point);
  }

  void _accumulate(LocationPoint point) {
    _sampleCount++;
    _accuracySum += point.accuracy;

    if (point.accuracy < _bestAccuracy) {
      _bestAccuracy = point.accuracy;
      _bestLatitude = point.latitude;
      _bestLongitude = point.longitude;
    }
  }

  StopEvent? _cancelOrClose(LocationPoint point) {
    if (!_confirmed) {
      _reset();
      return null;
    }

    final stop = _snapshot(point, endTime: point.timestamp);
    _reset();
    return StopEvent(kind: StopEventKind.closed, stop: stop);
  }

  RecordedStop _snapshot(LocationPoint? latest, {DateTime? endTime}) {
    return RecordedStop(
      tripId: tripId,
      startTime: _candidateStart!,
      endTime: endTime,
      latitude: _bestLatitude,
      longitude: _bestLongitude,
      horizontalAccuracy: _bestAccuracy.isFinite ? _bestAccuracy : 0,
      averageAccuracy: _sampleCount == 0 ? 0 : _accuracySum / _sampleCount,
      sampleCount: _sampleCount,
    );
  }

  void _reset() {
    _candidateStart = null;
    _anchorLatitude = null;
    _anchorLongitude = null;
    _bestAccuracy = double.infinity;
    _accuracySum = 0;
    _sampleCount = 0;
    _confirmed = false;
  }

  /// Haversine, matching the analyzer rather than pulling in a plugin the
  /// tests would then need a platform for.
  static double _metresBetween(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const earthRadius = 6371000.0;
    const toRadians = math.pi / 180.0;

    final dLat = (lat2 - lat1) * toRadians;
    final dLon = (lon2 - lon1) * toRadians;

    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * toRadians) *
            math.cos(lat2 * toRadians) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);

    return earthRadius * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }
}
