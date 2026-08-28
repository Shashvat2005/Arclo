import 'dart:async';
import 'dart:io';

import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/database/dao/location_point_dao.dart';
import 'package:car_tracker/database/dao/stop_dao.dart';
import 'package:car_tracker/database/dao/trip_dao.dart';
import 'package:car_tracker/database/dao/trip_segment_dao.dart';
import 'package:car_tracker/core/navigation/trip_type.dart';
import 'package:car_tracker/design/brand/arclo_brand.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/navigation_metadata.dart';
import 'package:car_tracker/models/recorded_stop.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/trip_segment.dart';
import 'package:car_tracker/repository/location_repository.dart';
import 'package:car_tracker/repository/stop_repository.dart';
import 'package:car_tracker/repository/trip_repository.dart';
import 'package:car_tracker/repository/trip_segment_repository.dart';
import 'package:car_tracker/services/export/gpx_exporter.dart';
import 'package:car_tracker/services/export/json_exporter.dart';
import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:car_tracker/services/trip/stop_detector.dart';
import 'package:car_tracker/services/trip/trip_durations.dart';
import 'package:car_tracker/services/trip/trip_statistics_service.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// What one location update did, for the UI to reflect.
///
/// The screen reads this; it never runs the filter, counts observations, or
/// decides what a stop is. Owning the pipeline in the service is what keeps a
/// second, divergent copy of the rules from growing inside a widget.
class RecordingUpdate {
  const RecordingUpdate({
    required this.observation,
    required this.result,
    this.savedPoint,
    this.stopChanged = false,
  });

  /// The raw fix, whatever the filter decided about it.
  final LocationPoint observation;

  final FilterResult result;

  /// The point that joined the route, or null when the filter kept it out.
  final LocationPoint? savedPoint;

  /// True when a stop was opened or closed by this fix.
  final bool stopChanged;

  bool get accepted => savedPoint != null;
}

class TripService {
  TripService._();

  static final TripService instance = TripService._();

  final TripRepository _tripRepository = TripRepository(TripDao());

  final LocationRepository _locationRepository = LocationRepository(
    LocationPointDao(),
  );

  final StopRepository _stopRepository = StopRepository(StopDao());

  final TripSegmentRepository _segmentRepository = TripSegmentRepository(
    TripSegmentDao(),
  );

  final List<LocationPoint> _pendingPoints = [];

  Timer? _flushTimer;

  static const int _batchSize = 10;

  static const Duration _flushInterval = Duration(seconds: 5);

  int? _currentTripId;

  /// Pause bookkeeping for the trip in progress.
  final PauseLedger _pauses = PauseLedger();

  /// True while the trip is paused, for callers that need to stay in step.
  bool get isPaused => _pauses.isPaused;

  /// The recording pipeline, owned here rather than by the screen.
  LocationFilter? _filter;
  StopDetector? _stopDetector;

  /// The travel mode the pipeline is currently configured for.
  ///
  /// Readable because the screen has to configure the *sensor* to match: the
  /// GPS activity hint and the map's bearing gate belong to the same fact as
  /// the filter and the stop detector, and a resumed trip takes its mode from
  /// the trip rather than from whatever the selector happens to show.
  TravelMode? _travelMode;

  /// How the trip in progress is being recorded, or null when none is.
  ///
  /// The mode of the open segment, not of the trip: a journey may be a walk,
  /// then a train, then a drive, and this is whichever of those is happening.
  TravelMode? get activeTravelMode => isRecording ? _travelMode : null;

  /// The segment in progress, or null when nothing is recording.
  ///
  /// Held in memory as well as in the database so a mode change can close it
  /// without a read; the row is the authority and this is kept in step with it.
  TripSegment? _activeSegment;

  TripSegment? get activeSegment => isRecording ? _activeSegment : null;

  /// The timestamp of the most recent fix the recorder was offered.
  ///
  /// Segment boundaries are stamped from this rather than from the device
  /// clock, so every time on a trip — its start, its end, its route points and
  /// its segment boundaries — comes from the same source. Mixing the two would
  /// put boundaries a second or two off the route they divide, which is
  /// exactly the timeline [TripSegmentStatistics] slices to attribute
  /// distance.
  DateTime? _lastObservedAt;

  /// Database id of the stop currently being written, if any.
  int? _openStopId;

  /// Every fix the recorder was offered, including those the filter kept out
  /// of the route. Paired with the accepted count it gives a real retention
  /// figure instead of the guess the app used to have to make.
  int _observedPoints = 0;

  /// True when the trip in progress was picked up after an interruption.
  ///
  /// Its observation count cannot be reconstructed — the fixes the filter saw
  /// before the app died were never stored — so the finished trip reports an
  /// unknown retention rather than a flattering one computed from the fixes
  /// that happen to have survived.
  bool _isRecoveredTrip = false;

  void _startFlushTimer() {
    _flushTimer?.cancel();
    _flushTimer = Timer.periodic(_flushInterval, (_) async {
      try {
        await _flushBuffer();
      } catch (e) {
        // The points stay buffered for the next tick. Letting this escape
        // would be an unhandled error inside a timer callback.
        debugPrint('Scheduled flush failed, will retry: $e');
      }
    });
  }

  Future<void> _flushBuffer() async {
    if (_pendingPoints.isEmpty) {
      return;
    }

    final points = List<LocationPoint>.from(_pendingPoints);

    _pendingPoints.clear();

    try {
      await _locationRepository.savePoints(points);
    } catch (e) {
      _pendingPoints.insertAll(0, points);

      rethrow;
    }
  }

  /// True while a trip is being recorded.
  ///
  /// The service is the single source of truth for this; a screen's own flag
  /// is a mirror of it, and can be checked against it.
  bool get isRecording => _currentTripId != null;

  /// The trip being recorded, or null. Read-only: only [startTrip] and
  /// [resumeInterruptedTrip] may set it.
  int? get currentTripId => _currentTripId;

  Future<void> startTrip({
    required String name,
    required LocationPoint startPoint,
    required int vehicleId,
    TravelMode travelMode = TravelMode.defaultMode,
    TripType type = TripType.tracking,
  }) async {
    // Starting on top of a live recording used to overwrite the current trip
    // id, abandoning a half-written trip in the database with no end time and
    // leaking its flush timer. Refusing is the honest outcome: the caller is
    // the only one that knows whether it meant to finish the first trip.
    if (isRecording) {
      throw StateError('A trip is already being recorded.');
    }

    final trip = Trip(
      name: name,
      vehicleId: vehicleId,

      startTime: startPoint.timestamp,
      createdAt: DateTime.now(),

      startLatitude: startPoint.latitude,
      startLongitude: startPoint.longitude,

      // The mode the journey *opens* in, and never updated afterwards. The
      // authority for how a journey was travelled is its segments; this stays
      // as a legacy and compatibility field whose meaning cannot go stale.
      travelMode: travelMode,

      // Recorded at the start rather than inferred at the end. A trip that
      // began under navigation is a navigation trip even if the user stopped
      // following the route halfway.
      type: type,
    );

    _currentTripId = await _tripRepository.startTrip(trip);

    _pauses.reset();

    // The journey's first segment, opening where the trip opens. Every trip
    // has at least one: a single-mode journey is just a journey with one.
    await _openSegment(
      tripId: _currentTripId!,
      travelMode: travelMode,
      at: startPoint.timestamp,
    );

    _configurePipeline(tripId: _currentTripId!, travelMode: travelMode);
    _openStopId = null;
    _observedPoints = 0;
    // The fix the journey opened from is a real observation, so a mode change
    // made before the next one arrives still has a GPS time to stamp itself
    // with rather than falling back to the device clock.
    _lastObservedAt = startPoint.timestamp;
    _isRecoveredTrip = false;

    _pendingPoints.clear();
    _startFlushTimer();
  }

  /// Changes how the user says they are travelling, mid-journey.
  ///
  /// This is the whole point of segments: a walk to the station, a train, then
  /// a car at the other end is **one** journey, and the user should not have
  /// to stop and start a recording to say so.
  ///
  /// What happens: the open segment is closed, a new one opens at the same
  /// instant, and the filter and stop detector are re-tuned for the new
  /// profile. What deliberately does *not* happen: no trip is created or
  /// finished, no route point is discarded or re-examined, no synthetic point
  /// bridges the change, and no stop is invented or cut short. Only the
  /// interpretation of *subsequent* fixes changes — see
  /// [LocationFilter.reconfigure] and [StopDetector.reconfigure], which
  /// explain why each keeps the state it keeps.
  ///
  /// This service opens and closes no GPS stream, here or anywhere: it holds
  /// no reference to `LocationService` at all, which is what keeps the
  /// recording pipeline independent of the sensor and lets a sensor failure
  /// stay a sensor failure. One part of a travel profile does live on the
  /// platform — Core Location's activity hint — and the screen re-points that
  /// separately, after this has returned. See `_setTravelMode` on Home.
  ///
  /// Nothing here is inferred. Arclo does not guess at a travel mode from
  /// speed, geometry or anything else; the user knows whether they are on a
  /// train, and this is them saying so.
  ///
  /// Returns false when there is nothing to change — no recording, or the
  /// mode asked for is already the active one. Never throws for either: a
  /// double tap on the mode already selected is not an error.
  Future<bool> changeTravelMode(TravelMode travelMode) async {
    final tripId = _currentTripId;
    if (tripId == null) return false;
    if (_travelMode == travelMode) return false;

    // One instant serves as both the old segment's end and the new one's
    // start, so the journey has no gap and no overlap at the boundary.
    //
    // Taken from the last fix rather than the device clock, so the boundary
    // lands on the same timeline as the trip's start and end and as every
    // route point. Before the first fix arrives there is nothing to take, and
    // the device clock is the only answer there is.
    //
    // Clamped past the open segment's start regardless: fixes can arrive out
    // of order, and a segment that ended before it began would make every
    // duration derived from it negative.
    final observed = _lastObservedAt ?? DateTime.now();
    final open = _activeSegment;
    final at = (open != null && !observed.isAfter(open.startTime))
        ? open.startTime
        : observed;

    // Closed first, and awaited. `idx_trip_segment_open` permits one open
    // segment per trip, so opening the next before closing this one would be
    // refused by the database — which is the invariant doing its job.
    if (open != null) {
      await _segmentRepository.save(open.closedAt(at));
    }

    await _openSegment(tripId: tripId, travelMode: travelMode, at: at);

    _travelMode = travelMode;
    _filter?.reconfigure(
      travelMode.profile.tune(
        TrackingSettingsService.instance.cachedAccuracyMode.filterSettings,
      ),
    );
    _stopDetector?.reconfigure(travelMode.profile);

    return true;
  }

  /// Writes a new open segment and adopts it.
  Future<void> _openSegment({
    required int tripId,
    required TravelMode travelMode,
    required DateTime at,
  }) async {
    final segment = TripSegment(
      tripId: tripId,
      travelMode: travelMode,
      startTime: at,
    );

    final id = await _segmentRepository.add(segment);
    _activeSegment = segment.copyWith(id: id);
  }

  /// Closes the segment in progress, if any, at [at].
  Future<void> _closeActiveSegment(DateTime at) async {
    final open = _activeSegment;
    _activeSegment = null;
    if (open == null) return;

    try {
      await _segmentRepository.save(open.closedAt(at));
    } catch (e) {
      // A segment that fails to write must not take the trip down with it,
      // for the same reason a stop must not.
      debugPrint('Failed to close travel-mode segment: $e');
    }
  }

  /// Ends any segment left open on [tripId], at the last moment it was seen.
  ///
  /// The counterpart of [_closeOpenStops], and used in the same places: a
  /// process that was killed leaves a segment open, and a trip that is being
  /// finished rather than resumed has to close it with a time it can defend.
  Future<void> _closeOpenSegments(int tripId, DateTime at) async {
    try {
      final segments = await _segmentRepository.forTrip(tripId);

      for (final segment in segments.where((s) => s.isOpen)) {
        await _segmentRepository.save(segment.closedAt(at));
      }
    } catch (e) {
      debugPrint('Failed to close open segments for trip $tripId: $e');
    }
  }

  /// Every travel-mode segment of a trip, in the order they were travelled.
  ///
  /// A legacy trip with no rows resolves to its single segment through
  /// [Trip.resolvedSegments] rather than here, so the caller sees the same
  /// shape either way.
  Future<List<TripSegment>> segmentsForTrip(int tripId) {
    return _segmentRepository.forTrip(tripId);
  }

  /// The travel modes many trips were recorded under, for a list view.
  ///
  /// Trips with no rows are absent, which is how a caller tells "one mode,
  /// recorded before segments existed" from "several modes".
  Future<Map<int, List<TravelMode>>> travelModesForTrips(
    Iterable<int> tripIds,
  ) {
    return _segmentRepository.modesForTrips(tripIds);
  }

  /// Builds the filter and the stop detector for one trip.
  ///
  /// Two settings compose here, and both survive: the user's accuracy mode
  /// decides how hard the sensor works and how much positional doubt is
  /// tolerated, and the travel mode decides what movement is physically
  /// possible. The user's automatic-stop duration is passed through untouched
  /// — a travel mode changes what standing still looks like, never how long it
  /// has to last.
  void _configurePipeline({
    required int tripId,
    required TravelMode travelMode,
  }) {
    final settings = TrackingSettingsService.instance;

    _travelMode = travelMode;

    _filter = LocationFilter(
      settings: travelMode.profile.tune(
        settings.cachedAccuracyMode.filterSettings,
      ),
    );

    _stopDetector = StopDetector.forTravel(
      tripId: tripId,
      profile: travelMode.profile,
      minimumStopDuration: settings.cachedStopThreshold,
    );
  }

  /// Feeds one fix through the whole recording pipeline.
  ///
  /// Filtering, route storage, stop detection and observation counting all
  /// happen here so they see the same fix and cannot drift apart. Fixes the
  /// route filter rejects still reach stop detection: while a car is parked
  /// those are the only fixes there are.
  Future<RecordingUpdate> recordPoint(LocationPoint point) async {
    final filter = _filter;
    if (_currentTripId == null || filter == null) {
      throw StateError('No active trip.');
    }

    _observedPoints++;
    _lastObservedAt = point.timestamp;

    final result = filter.process(point);

    LocationPoint? saved;
    if (result.accepted) {
      saved = await savePoint(result.observation);
    }

    // A paused trip is not observing anything: the user has said so, and the
    // stream is torn down anyway. Guarding here too means a late-delivered fix
    // cannot end a stop that the pause should own.
    var stopChanged = false;
    if (!_pauses.isPaused && result.isUsableObservation) {
      stopChanged = await _applyStopEvent(
        _stopDetector?.observe(point, assessment: result.assessment),
      );
    }

    return RecordingUpdate(
      observation: point,
      result: result,
      savedPoint: saved,
      stopChanged: stopChanged,
    );
  }

  /// Persists whatever the detector decided. Returns true when something
  /// user-visible changed.
  Future<bool> _applyStopEvent(StopEvent? event) async {
    if (event == null) return false;

    try {
      switch (event.kind) {
        case StopEventKind.opened:
          _openStopId = await _stopRepository.add(event.stop);
          return true;

        case StopEventKind.updated:
          final id = _openStopId;
          if (id == null) return false;
          await _stopRepository.save(event.stop.copyWith(id: id));
          return false;

        case StopEventKind.closed:
          final id = _openStopId;
          _openStopId = null;
          if (id == null) return false;
          await _stopRepository.save(event.stop.copyWith(id: id));
          return true;
      }
    } catch (e) {
      // A stop that fails to write must not take the trip down with it.
      debugPrint('Failed to record stop: $e');
      return false;
    }
  }

  /// Stops recorded so far for the trip in progress.
  Future<List<RecordedStop>> stopsForTrip(int tripId) {
    return _stopRepository.forTrip(tripId);
  }

  /// Marks the trip paused. Idempotent, and a no-op without an active trip.
  ///
  /// Pausing is the only thing that legitimately makes recording time shorter
  /// than elapsed time, so it is accounted for here rather than inferred later
  /// from gaps in the GPS points.
  void pauseTrip() {
    if (_currentTripId == null) return;
    _pauses.pause(DateTime.now());
  }

  /// Ends the current pause and banks its length. Idempotent.
  void resumeTrip() {
    _pauses.resume(DateTime.now());
  }

  Future<LocationPoint> savePoint(LocationPoint point) async {
    if (_currentTripId == null) {
      throw Exception('No active trip.');
    }

    final dbPoint = point.copyWith(tripId: _currentTripId);

    _pendingPoints.add(dbPoint);

    if (_pendingPoints.length >= _batchSize) {
      await _flushBuffer();
    }

    return dbPoint;
  }

  Future<void> savePoints(List<LocationPoint> points) async {
    if (points.isEmpty) return;

    await _locationRepository.savePoints(points);
  }

  Future<void> finishTrip({
    required LocationPoint endPoint,
    String? tripName,
    NavigationMetadata? navigation,
  }) async {
    //----------------------------------------------------------
    // Flush any remaining buffered points
    //
    // Before anything else, and deliberately allowed to throw: a trip must not
    // be marked finished while some of its route is still only in memory. The
    // periodic timer keeps running until the commit succeeds, so a failure
    // here leaves the buffer draining rather than stranded.
    //----------------------------------------------------------

    await _flushBuffer();

    //----------------------------------------------------------
    // No active trip
    //----------------------------------------------------------

    if (_currentTripId == null) {
      return;
    }

    //----------------------------------------------------------
    // Get existing trip
    //----------------------------------------------------------

    final trip = await _tripRepository.getTrip(_currentTripId!);

    if (trip == null) {
      _currentTripId = null;
      return;
    }

    //----------------------------------------------------------
    // Get all location points for the trip and calculate statistics
    //----------------------------------------------------------

    final route = await _locationRepository.getTripRoute(_currentTripId!);
    final statistics = TripStatisticsService().calculate(route);

    //----------------------------------------------------------
    // Update trip with end point, name, and calculated statistics
    //----------------------------------------------------------

    // Close whatever stop was still open. The trip ends at endPoint, so that
    // is where the stop ends too.
    await _applyStopEvent(_stopDetector?.finish(endPoint.timestamp));

    // And the segment the user was travelling under, at the same instant. A
    // journey that ends leaves nothing open behind it.
    await _closeActiveSegment(endPoint.timestamp);
    await _closeOpenSegments(_currentTripId!, endPoint.timestamp);

    // Stopping while still paused: the trip's end point is the last fix from
    // before the pause began, so the open pause falls entirely outside
    // [startTime, endTime]. Dropping it keeps the totals self-consistent
    // without inventing an end timestamp the GPS never gave us.
    _pauses.discardOpenPause();

    final startTime = trip.startTime;

    // Total is the session itself, never the span of the stored points: the
    // filter stops accepting points as soon as the car is stationary, which is
    // not the user stopping the recording.
    final durations = RecordedDurations.from(
      total: startTime == null
          ? Duration.zero
          : endPoint.timestamp.difference(startTime),
      paused: _pauses.total,
      movingSeconds: statistics.movingDuration,
    );

    final finishedTrip = trip.copyWith(
      endTime: endPoint.timestamp,
      endLatitude: endPoint.latitude,
      endLongitude: endPoint.longitude,
      name: (tripName != null && tripName.isNotEmpty) ? tripName : trip.name,
      totalDistance: statistics.totalDistance,
      totalDuration: durations.totalSeconds,
      movingDuration: statistics.movingDuration,
      stopDuration: durations.stoppedSeconds,
      pausedDuration: durations.pausedSeconds,
      pointCount: statistics.pointCount,
      // Unknown for a recovered trip: the observations from before the
      // interruption were never stored, so any figure here would be made up.
      observedPointCount: _isRecoveredTrip ? null : _observedPoints,
      // Over the recording, to stay consistent with the duration above.
      averageSpeed: durations.averageSpeed(statistics.totalDistance),
      movingAverageSpeed: statistics.movingAverageSpeed,
      maxSpeed: statistics.maxSpeed,
      maxElevation: statistics.maxElevation,
      minElevation: statistics.minElevation,

      // Navigation metadata, where there was any. Deliberately alongside the
      // measured statistics rather than mixed into them: the planned figures
      // are what a router promised and the rest is what the GPS saw, and the
      // only reason to keep both is to be able to tell them apart.
      destinationLatitude: navigation?.destination?.latitude,
      destinationLongitude: navigation?.destination?.longitude,
      destinationName: navigation?.destinationName,
      plannedDistance: navigation?.plannedDistance,
      plannedDuration: navigation?.plannedDuration,
      finalPlannedDistance: navigation?.finalPlannedDistance,
      finalPlannedDuration: navigation?.finalPlannedDuration,
      rerouteCount: navigation?.rerouteCount,
    );

    //----------------------------------------------------------
    // Save
    //----------------------------------------------------------

    // The single atomic commit. Everything above is either idempotent or a
    // read; if this throws, the trip stays open in the database and in this
    // service, which is what makes a failed save retryable instead of lost.
    await _tripRepository.finishTrip(finishedTrip);

    //----------------------------------------------------------
    // Cleanup, only now that the trip is safely on disk
    //----------------------------------------------------------

    _flushTimer?.cancel();
    _flushTimer = null;
    _pendingPoints.clear();

    _currentTripId = null;
    _pauses.reset();
    _filter = null;
    _stopDetector = null;
    _activeSegment = null;
    _travelMode = null;
    _lastObservedAt = null;
    _openStopId = null;
    _observedPoints = 0;
  }

  /// Trips that reached a clean end.
  ///
  /// A row with no end time is a recording that was interrupted, not a trip.
  /// It has no distance, no duration and no statistics, so showing it in the
  /// history or counting it in a vehicle's totals would be reporting a journey
  /// that never finished. Recovery deals with those separately.
  Future<List<Trip>> getTrips() async {
    final trips = await _tripRepository.getAllTrips();
    return trips.where((trip) => trip.endTime != null).toList();
  }

  /// Recordings that were interrupted before they could be finished.
  ///
  /// "Interrupted" is read straight off the existing schema — a trip row with
  /// no end time — rather than from a new status column: the app only ever
  /// writes an end time as part of finishing, so its absence already means
  /// exactly this. The trip currently being recorded is excluded, since it is
  /// unfinished on purpose.
  ///
  /// Newest first, so a caller offering recovery deals with the most recent
  /// one rather than an arbitrary row.
  Future<List<Trip>> interruptedTrips() async {
    final trips = await _tripRepository.getAllTrips();

    final interrupted = trips
        .where((trip) => trip.endTime == null && trip.id != _currentTripId)
        .toList();

    interrupted.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return interrupted;
  }

  /// Picks an interrupted trip back up, keeping its identity.
  ///
  /// The same row, the same id, the same route: everything recorded before the
  /// interruption stays part of the trip, and everything recorded afterwards
  /// is appended to it. No second trip is created.
  ///
  /// The filter starts empty on purpose. Its previous anchor is minutes or
  /// hours old, and judging the first new fix against it would either reject a
  /// legitimate position or accept a jump; the gap is handled where it belongs,
  /// in how the route is drawn.
  Future<void> resumeInterruptedTrip(Trip trip) async {
    if (isRecording) {
      throw StateError('A trip is already being recorded.');
    }

    final id = trip.id;
    if (id == null) {
      throw ArgumentError('Cannot resume a trip that was never saved.');
    }

    _currentTripId = id;
    _isRecoveredTrip = true;

    // A stop that was still open when the app died cannot be continued: the
    // detector holding it is gone, and nothing observed the interval since.
    // Closing it at its last known moment is the honest reading.
    await _closeOpenStops(id);

    _pauses.reset();

    // The segment left open by the interruption is picked back up rather than
    // closed. A stop cannot be continued because nothing watched the interval;
    // a segment can, because it is not an observation — it is the user's
    // statement that they were on a train, and being killed mid-journey did
    // not make that untrue. Resuming into a fresh segment would split one
    // continuous train ride in two at the point the process happened to die.
    final open = await _segmentRepository.openSegment(id);

    // Older trips, and any whose segment row is somehow missing, open one at
    // the point recording resumes, under the mode the trip started in. That
    // is the earliest moment this build can honestly claim to know about.
    if (open == null) {
      await _openSegment(
        tripId: id,
        travelMode: trip.resolvedTravelMode,
        at: DateTime.now(),
      );
    } else {
      _activeSegment = open;
    }

    // Resumed under the mode of that segment, not whatever is selected now:
    // half a journey filtered as a walk and half as a drive would be two
    // different measurements of the same stretch.
    _configurePipeline(
      tripId: id,
      travelMode: _activeSegment?.travelMode ?? trip.resolvedTravelMode,
    );
    _openStopId = null;
    _observedPoints = 0;
    _lastObservedAt = null;

    _pendingPoints.clear();
    _startFlushTimer();
  }

  /// Closes an interrupted trip using only what was actually recorded.
  ///
  /// The end point is the last stored route point, so the trip ends where the
  /// recording really stopped. Nothing is invented to bridge the interruption.
  /// Returns false when there is nothing to close it with.
  Future<bool> finishInterruptedTrip(Trip trip) async {
    if (isRecording) {
      throw StateError('A trip is already being recorded.');
    }

    final id = trip.id;
    if (id == null) return false;

    final route = await _locationRepository.getTripRoute(id);
    if (route.isEmpty) return false;

    await _closeOpenStops(id);

    // The journey ends where the recording really stopped, so its last
    // segment ends there too. Nothing is invented to bridge the interruption.
    await _closeOpenSegments(id, route.last.timestamp);

    // Adopt the trip just long enough to run the ordinary finish path, so an
    // interrupted trip is closed by exactly the same code — and the same
    // statistics — as any other.
    _currentTripId = id;
    _isRecoveredTrip = true;
    _pauses.reset();
    _stopDetector = null;
    _activeSegment = null;
    _openStopId = null;
    _observedPoints = 0;
    _pendingPoints.clear();

    await finishTrip(endPoint: route.last);
    return true;
  }

  /// Deletes an interrupted trip and everything recorded under it.
  ///
  /// Stops go with it through the foreign key; the route is removed
  /// explicitly. Other trips are untouched.
  Future<void> discardInterruptedTrip(int tripId) async {
    if (tripId == _currentTripId) {
      throw StateError('Cannot discard the trip that is recording.');
    }
    await deleteTrip(tripId);
  }

  /// Abandons the recording in progress and deletes everything it collected.
  ///
  /// The same [deleteTrip] every other deletion goes through — a second
  /// removal path is how two of them end up disagreeing about what a stop or
  /// a route point belongs to. What is different here is only the order: the
  /// recorder lets go of the trip first, so nothing is still writing to rows
  /// that are about to disappear.
  ///
  /// Idempotent: discarding when nothing is recording does nothing.
  Future<void> discardCurrentTrip() async {
    final tripId = _currentTripId;
    if (tripId == null) return;

    // Buffered points are dropped rather than flushed. They belong to a trip
    // the user has just said they do not want.
    _pendingPoints.clear();
    _flushTimer?.cancel();
    _flushTimer = null;

    _currentTripId = null;
    _filter = null;
    _stopDetector = null;
    // Dropped rather than closed: the rows go with the trip through the
    // table's ON DELETE CASCADE, and closing one on the way out would be a
    // write to a row that is about to disappear.
    _activeSegment = null;
    _travelMode = null;
    _lastObservedAt = null;
    _openStopId = null;
    _observedPoints = 0;
    _isRecoveredTrip = false;
    _pauses.reset();

    await deleteTrip(tripId);
  }

  /// Drops every trace of the recording from memory, leaving the rows alone.
  ///
  /// What being killed does, and the only honest way for a test to produce an
  /// interrupted trip that really was recorded rather than assembled from DAO
  /// calls. Buffered points are flushed first, because a process that dies
  /// after a batch was committed is the case recovery has to handle; anything
  /// still in memory when it died was simply never written.
  @visibleForTesting
  Future<void> abandonForTesting() async {
    await _flushBuffer();

    _flushTimer?.cancel();
    _flushTimer = null;
    _pendingPoints.clear();

    _currentTripId = null;
    _filter = null;
    _stopDetector = null;
    _activeSegment = null;
    _travelMode = null;
    _lastObservedAt = null;
    _openStopId = null;
    _observedPoints = 0;
    _isRecoveredTrip = false;
    _pauses.reset();
  }

  /// Ends any stop left open on [tripId], at the last moment it was seen.
  Future<void> _closeOpenStops(int tripId) async {
    try {
      final stops = await _stopRepository.forTrip(tripId);

      for (final stop in stops.where((s) => s.endTime == null)) {
        await _stopRepository.save(stop.copyWith(endTime: stop.startTime));
      }
    } catch (e) {
      debugPrint('Failed to close open stops for trip $tripId: $e');
    }
  }

  Future<List<LocationPoint>> getRoute(int tripId) async {
    return await _locationRepository.getTripRoute(tripId);
  }

  Future<void> deleteTrip(int tripId) async {
    await _locationRepository.deleteTripRoute(tripId);

    await _tripRepository.deleteTrip(tripId);
  }

  /// Deletes all trips and their associated location points.
  Future<void> clearAllTrips() async {
    await _locationRepository.deleteAllPoints();
    await _tripRepository.deleteAllTrips();
  }

  /// Exports all trips as GPX and CSV files.
  /// Returns the directory path where files were saved.
  Future<String> exportAllTrips() async {
    final trips = await _tripRepository.getAllTrips();

    if (trips.isEmpty) {
      throw Exception('No trips to export');
    }

    final documentsDirectory = await getApplicationDocumentsDirectory();
    final exportDirectory = Directory(
      '${documentsDirectory.path}/${Arclo.fileCreator}_Export_${DateTime.now().toIso8601String().replaceAll(':', '-')}',
    );

    if (!await exportDirectory.exists()) {
      await exportDirectory.create(recursive: true);
    }

    // Export each trip
    for (final trip in trips) {
      final route = await _locationRepository.getTripRoute(trip.id!);

      if (route.isNotEmpty) {
        final safeName = trip.name.isNotEmpty
            ? trip.name.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_')
            : 'Trip_${trip.id}';

        final tripDir = Directory('${exportDirectory.path}/$safeName');
        if (!await tripDir.exists()) {
          await tripDir.create(recursive: true);
        }

        // Export GPX
        final gpxContent = await GPXExporter().export(
          tripName: trip.name.isNotEmpty ? trip.name : 'Trip ${trip.id}',
          points: route,
        );
        final gpxFile = File('${tripDir.path}/trip.gpx');
        await gpxFile.writeAsString(gpxContent);

        // Export JSON
        final jsonContent = await JsonExporter().export(
          tripName: trip.name.isNotEmpty ? trip.name : 'Trip ${trip.id}',
          points: route,
        );
        final jsonFile = File('${tripDir.path}/trip.json');
        await jsonFile.writeAsString(jsonContent);
      }
    }

    // Create a combined CSV file
    await _createCombinedCsv(exportDirectory, trips);

    return exportDirectory.path;
  }

  Future<void> _createCombinedCsv(Directory exportDir, List<Trip> trips) async {
    final csvFile = File('${exportDir.path}/all_trips.csv');
    final buffer = StringBuffer();

    // CSV Header
    buffer.writeln(
      'Trip ID,Trip Name,Start Time,End Time,Distance (km),Duration (min),Moving Duration (min),Stop Duration (min),Avg Speed (km/h),Max Speed (km/h),Max Elevation (m),Min Elevation (m),Points Count',
    );

    for (final trip in trips) {
      final distanceKm = (trip.totalDistance ?? 0) / 1000;
      final totalMin = (trip.totalDuration ?? 0) / 60;
      final movingMin = (trip.movingDuration ?? 0) / 60;
      final stopMin = (trip.stopDuration ?? 0) / 60;
      final avgSpeedKmh = (trip.averageSpeed ?? 0) * 3.6;
      final maxSpeedKmh = (trip.maxSpeed ?? 0) * 3.6;

      buffer.writeln(
        '${trip.id},'
        '"${trip.name.replaceAll('"', '""')}",'
        '${trip.startTime?.toIso8601String() ?? ''},'
        '${trip.endTime?.toIso8601String() ?? ''},'
        '${distanceKm.toStringAsFixed(2)},'
        '${totalMin.toStringAsFixed(1)},'
        '${movingMin.toStringAsFixed(1)},'
        '${stopMin.toStringAsFixed(1)},'
        '${avgSpeedKmh.toStringAsFixed(1)},'
        '${maxSpeedKmh.toStringAsFixed(1)},'
        '${(trip.maxElevation ?? 0).toStringAsFixed(1)},'
        '${(trip.minElevation ?? 0).toStringAsFixed(1)},'
        '${trip.pointCount ?? 0}',
      );
    }

    await csvFile.writeAsString(buffer.toString());
  }
}
