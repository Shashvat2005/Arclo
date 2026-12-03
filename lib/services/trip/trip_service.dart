import 'dart:async';
import 'dart:io';

import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/core/location/location_quality.dart';
import 'package:car_tracker/core/location/route_segments.dart';
import 'package:car_tracker/core/location/recording_timestamp.dart';
import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/core/location/route_view.dart';
import 'package:car_tracker/database/dao/location_point_dao.dart';
import 'package:car_tracker/database/dao/stop_dao.dart';
import 'package:car_tracker/database/dao/trip_dao.dart';
import 'package:car_tracker/database/dao/vehicle_dao.dart';
import 'package:car_tracker/core/navigation/trip_type.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/navigation_metadata.dart';
import 'package:car_tracker/models/recorded_stop.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/trip_leg.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/repository/location_repository.dart';
import 'package:car_tracker/repository/stop_repository.dart';
import 'package:car_tracker/repository/trip_repository.dart';
import 'package:car_tracker/services/export/gpx_exporter.dart';
import 'package:car_tracker/services/export/trip_csv_columns.dart';
import 'package:car_tracker/services/export/trip_export_files.dart';
import 'package:car_tracker/services/export/json_exporter.dart';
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

  /// The point accepted for the live route, possibly still in the write buffer.
  final LocationPoint? savedPoint;

  /// True when the detector opened or closed a stop on this fix.
  final bool stopChanged;

  bool get accepted => savedPoint != null;
}

class TripService {
  TripService._();

  static final TripService instance = TripService._();

  final TripRepository _tripRepository = TripRepository(TripDao());
  final TripDao _trips = TripDao();

  final LocationRepository _locationRepository = LocationRepository(
    LocationPointDao(),
  );

  final StopRepository _stopRepository = StopRepository(StopDao());

  final List<LocationPoint> _pendingPoints = [];
  Future<void>? _pointWrite;
  final _routeSaveHealth = ValueNotifier<RouteSaveHealth>((
    failed: false,
    lastSavedAt: null,
  ));

  ValueListenable<RouteSaveHealth> get routeSaveHealth => _routeSaveHealth;

  Timer? _flushTimer;

  static const int _batchSize = 10;

  static const Duration _flushInterval = Duration(seconds: 5);

  int? _currentTripId;
  TripLeg? _activeLeg;
  DateTime? _lastLegFix;
  Future<void>? _recordingOperation;

  TripLeg? get activeLeg => _activeLeg;

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final pending = _recordingOperation;
    final result = pending == null
        ? operation()
        : pending.then((_) => operation());
    final completion = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _recordingOperation = completion;
    unawaited(
      completion.then((_) {
        if (identical(_recordingOperation, completion)) {
          _recordingOperation = null;
        }
      }),
    );
    return result;
  }

  /// Pause bookkeeping for the trip in progress.
  final PauseLedger _pauses = PauseLedger();

  /// True while the trip is paused, for callers that need to stay in step.
  bool get isPaused => _pauses.isPaused;

  /// The recording pipeline, owned here rather than by the screen.
  LocationFilter? _filter;
  StopDetector? _stopDetector;

  bool get isStationary => _stopDetector?.hasOpenStop ?? false;

  final _pendingStops = <_PendingStop>{};
  _PendingStop? _activeStop;
  final _stopSaveFailed = ValueNotifier(false);
  bool _stopRetryScheduled = false;

  ValueListenable<bool> get stopSaveFailed => _stopSaveFailed;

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
      final tripId = _currentTripId;
      if (!_stopRetryScheduled && _pendingStops.isNotEmpty) {
        _stopRetryScheduled = true;
        try {
          await _serialize(() async {
            if (tripId == _currentTripId) await _tryFlushStops();
          });
        } finally {
          _stopRetryScheduled = false;
        }
      }
    });
  }

  Future<void> _flushBuffer() async {
    while (_pointWrite != null || _pendingPoints.isNotEmpty) {
      final inFlight = _pointWrite;
      if (inFlight != null) {
        await inFlight;
        continue;
      }

      final write = _writePendingPoints();
      _pointWrite = write;
      try {
        await write;
      } finally {
        _pointWrite = null;
      }
    }
  }

  Future<void> _writePendingPoints() async {
    final points = List<LocationPoint>.from(_pendingPoints);

    _pendingPoints.clear();

    try {
      await _locationRepository.savePoints(points);
    } catch (e) {
      _pendingPoints.insertAll(0, points);
      _routeSaveHealth.value = (
        failed: true,
        lastSavedAt: _routeSaveHealth.value.lastSavedAt,
      );

      rethrow;
    }
    _routeSaveHealth.value = (
      failed: false,
      lastSavedAt: points.any((point) => point.isOnRoute)
          ? DateTime.now()
          : _routeSaveHealth.value.lastSavedAt,
    );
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
    required int? vehicleId,
    TravelMode? mode,
    TripType type = TripType.tracking,
  }) => _serialize(() async {
    // Starting on top of a live recording used to overwrite the current trip
    // id, abandoning a half-written trip in the database with no end time and
    // leaking its flush timer. Refusing is the honest outcome: the caller is
    // the only one that knows whether it meant to finish the first trip.
    if (isRecording) {
      throw StateError('A trip is already being recorded.');
    }
    if (mode != null) _validateModeVehicle(mode, vehicleId);
    final point = RecordingTimestamp.normalize(startPoint, DateTime.now());
    if (point == null) {
      throw ArgumentError('Start location is dated in the future.');
    }
    final leg = mode == null
        ? null
        : TripLeg(mode: mode, start: point.timestamp, vehicleId: vehicleId);

    final trip = Trip(
      name: name,
      vehicleId: vehicleId,

      startTime: point.timestamp,
      createdAt: DateTime.now(),

      startLatitude: point.latitude,
      startLongitude: point.longitude,

      // Recorded at the start rather than inferred at the end. A trip that
      // began under navigation is a navigation trip even if the user stopped
      // following the route halfway.
      type: type,
    );

    _currentTripId = await _tripRepository.startTrip(trip, leg: leg);
    _activeLeg = leg;
    _lastLegFix = null;

    _pauses.reset();

    _configurePipeline(tripId: _currentTripId!);
    _resetStopPersistence();
    _observedPoints = 0;
    _isRecoveredTrip = false;

    _pendingPoints.clear();
    _routeSaveHealth.value = (failed: false, lastSavedAt: null);
    _startFlushTimer();
  });

  Future<List<TripLeg>> legsForTrip(int tripId) => _trips.getLegs(tripId);

  Future<Trip?> getTrip(int tripId) => _tripRepository.getTrip(tripId);
  Future<Map<int, Set<int>>> getLegVehicles() => _trips.getLegVehicles();

  Future<void> postFilter(
    int tripId,
    FilterSettings? settings,
  ) => _serialize(() async {
    final trip = await _tripRepository.getTrip(tripId);
    if (trip == null || trip.endTime == null) {
      throw StateError('Choose a completed trip.');
    }
    final source = await getRoute(tripId);
    if (source.isEmpty) throw StateError('This trip has no retained points.');
    final saved = RouteView.forSavedRoute(
      trip.savedRoute,
      hasRejectedPoints: source.any((point) => point.isFiltered != 0),
    );
    if (settings == null && saved.showsOriginal) {
      throw StateError('Select custom settings to filter the original route.');
    }
    final legs = await _trips.getLegs(tripId);
    var legIndex = 0;
    var filter = settings == null ? null : LocationFilter(settings: settings);
    LocationPoint? previous;
    final accepted = <LocationPoint>[];
    final flags = <int, bool>{};
    for (final point in source) {
      final before = legIndex;
      while (legIndex + 1 < legs.length &&
          !point.timestamp.isBefore(legs[legIndex + 1].start)) {
        legIndex++;
      }
      if (settings != null &&
          (legIndex != before ||
              (previous != null && RouteGap.isGap(previous, point)))) {
        filter = LocationFilter(settings: settings);
      }
      final keep =
          settings == null ||
          (point.accuracy <= settings.maxAccuracy &&
              !(point.speed > settings.maxSpeed) &&
              filter!.process(point).accepted);
      if (keep) accepted.add(point);
      flags[point.id!] = keep;
      previous = point;
    }
    if (accepted.isEmpty) {
      throw StateError(
        'No points match these settings. Try a higher GPS accuracy limit.',
      );
    }
    final stats = TripStatisticsService().calculate(
      accepted,
      excludeGaps: legs.isNotEmpty,
    );
    final durations = RecordedDurations.from(
      total: trip.endTime!.difference(trip.startTime ?? trip.createdAt),
      paused: Duration(seconds: (trip.pausedDuration ?? 0).round()),
      movingSeconds: stats.movingDuration,
    );
    await _trips.updateFilteredRoute(
      tripId,
      {
        DatabaseConstants.tripSavedRoute:
            (saved.showsOriginal ? RouteView.both : RouteView.filtered).name,
        DatabaseConstants.tripTotalDistance: stats.totalDistance,
        DatabaseConstants.tripMovingDuration: durations.movingSeconds,
        DatabaseConstants.tripStopDuration: durations.stoppedSeconds,
        DatabaseConstants.tripAverageSpeed: durations.averageSpeed(
          stats.totalDistance,
        ),
        DatabaseConstants.tripMovingAverageSpeed: stats.movingAverageSpeed,
        DatabaseConstants.tripMaxSpeed: stats.maxSpeed,
        DatabaseConstants.tripMaxElevation: stats.maxElevation,
        DatabaseConstants.tripMinElevation: stats.minElevation,
        DatabaseConstants.tripPointCount: accepted.length,
      },
      flags,
      previousView: trip.savedRoute,
    );
  });

  Future<void> changeMode(
    TravelMode mode, {
    int? vehicleId,
    DateTime? at,
  }) => _serialize(() async {
    _validateModeVehicle(mode, vehicleId);
    final id = _currentTripId;
    if (id == null) throw StateError('No active trip.');
    final previous = _activeLeg;
    if (previous?.mode == mode && previous?.vehicleId == vehicleId) return;
    final legacy = previous == null ? await _tripRepository.getTrip(id) : null;
    final previousStart =
        previous?.start ?? legacy?.startTime ?? legacy?.createdAt;
    var start = at ?? DateTime.now();
    for (final time in [previousStart, _lastLegFix].whereType<DateTime>()) {
      if (start.millisecondsSinceEpoch <= time.millisecondsSinceEpoch) {
        start = time.add(const Duration(milliseconds: 1));
      }
    }
    final next = TripLeg(mode: mode, start: start, vehicleId: vehicleId);
    await _trips.switchLeg(
      id,
      next,
      previousFallback: legacy == null
          ? null
          : TripLeg(
              mode: legacy.vehicleId == null ? TravelMode.walk : TravelMode.car,
              start: previousStart!,
              end: start,
              vehicleId: legacy.vehicleId,
            ),
    );
    await _applyStopEvent(_stopDetector?.finish(start));
    _activeLeg = next;
    _lastLegFix = null;
    _configurePipeline(tripId: id);
  });

  Future<void> replaceLegs(Trip trip, List<TripLeg> legs) async {
    final id = trip.id;
    final end = trip.endTime;
    if (id == null || end == null || legs.isEmpty) {
      throw StateError('Only saved trips can be edited.');
    }
    var expectedStart = trip.startTime ?? trip.createdAt;
    for (final leg in legs) {
      _validateModeVehicle(leg.mode, leg.vehicleId);
      final boundary = leg.end;
      if (boundary == null ||
          !leg.start.isAtSameMomentAs(expectedStart) ||
          boundary.isBefore(leg.start) ||
          (legs.length > 1 && boundary.isAtSameMomentAs(leg.start))) {
        throw ArgumentError(
          'Legs must cover the trip without gaps or overlaps.',
        );
      }
      expectedStart = boundary;
    }
    if (!expectedStart.isAtSameMomentAs(end)) {
      throw ArgumentError('Legs must end at the end of the trip.');
    }
    await _trips.replaceLegs(id, legs);
  }

  void _validateModeVehicle(TravelMode mode, int? vehicleId) {
    if ((mode == TravelMode.car) != (vehicleId != null)) {
      throw ArgumentError('Select a vehicle for each car leg.');
    }
  }

  /// Configures a new recording from the saved tracking preferences.
  void _configurePipeline({required int tripId}) {
    final profile = TrackingSettingsService.instance.profileFor(
      _activeLeg?.mode,
    );

    _filter = LocationFilter(settings: profile.filter);

    _stopDetector = StopDetector(
      tripId: tripId,
      stationarySpeed: profile.stationarySpeed,
      movingSpeed: profile.movingSpeed,
      minimumDriftTolerance: profile.stopDrift,
      minimumStopDuration: profile.stopThreshold,
    );
  }

  /// Feeds one fix through the whole recording pipeline.
  ///
  /// Filtering, route storage, stop detection and observation counting all
  /// happen here so they see the same fix and cannot drift apart. Fixes the
  /// route filter rejects still reach stop detection: while a car is parked
  /// those are the only fixes there are.
  Future<RecordingUpdate> recordPoint(
    LocationPoint fix, {
    DateTime? receivedAt,
  }) {
    final point = RecordingTimestamp.normalize(
      fix,
      receivedAt ?? DateTime.now(),
    );
    return _serialize(() async {
      final filter = _filter;
      if (_currentTripId == null || filter == null) {
        throw StateError('No active trip.');
      }

      final leg = _activeLeg;
      if (point == null ||
          _pauses.isPaused ||
          (leg != null && point.timestamp.isBefore(leg.start))) {
        return RecordingUpdate(
          observation: fix,
          result: FilterResult(
            type: FilterResultType.invalidTimestamp,
            observation: fix,
            assessment: LocationQualityRating.assess(fix),
          ),
        );
      }
      _observedPoints++;
      final anchor = filter.lastAcceptedPoint;
      if (leg != null &&
          anchor != null &&
          point.accuracy <= filter.settings.maxAccuracy &&
          !(point.speed > filter.settings.maxSpeed) &&
          LocationQualityRating.assess(point).isUsable &&
          RouteGap.isGap(anchor, point)) {
        filter.reset();
      }
      final result = filter.process(point);

      // Buffer every usable fix with its filter verdict so the user can choose
      // which route to keep when the recording ends.
      //
      // `savedPoint` deliberately keeps its old meaning — the fix that joined
      // the route — because the map, the distance and every statistic are built
      // from route membership, not from what happens to be in the table.
      LocationPoint? saved;
      if (result.isUsableObservation) {
        if (_lastLegFix == null || point.timestamp.isAfter(_lastLegFix!)) {
          _lastLegFix = point.timestamp;
        }
        final buffered = _queuePoint(
          result.observation.copyWith(isFiltered: result.accepted ? 0 : 1),
        );
        if (result.accepted) saved = buffered;
        try {
          await _flushIfFull();
        } catch (e) {
          // The failed transaction left the batch queued for the timer to retry.
          // Keep updating the live route and stop detector while it is pending.
          debugPrint('Recording flush failed, will retry: $e');
        }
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
    });
  }

  Future<bool> _applyStopEvent(StopEvent? event) async {
    if (event == null) return false;
    _queueStopEvent(event);
    // Retry on the flush timer once a write has failed. New observations can
    // update the queued snapshot while SQLite is unavailable.
    if (!_stopSaveFailed.value) await _tryFlushStops();
    return event.kind != StopEventKind.updated;
  }

  void _queueStopEvent(StopEvent event) {
    // The detector produces one open event per break. Carry the same pending
    // object through updates and closure, even if the insert has yet to run.
    final pending = event.kind == StopEventKind.opened
        ? _PendingStop(event.stop)
        : _activeStop!;
    pending.snapshot = event.stop;
    _pendingStops.add(pending);
    _activeStop = event.kind == StopEventKind.closed ? null : pending;
  }

  Future<void> _tryFlushStops() async {
    try {
      await _flushPendingStops();
    } catch (e) {
      debugPrint('Stop save failed, will retry: $e');
    }
  }

  // Runs under the recording operation queue, just like detection and discard.
  Future<void> _flushPendingStops() async {
    while (_pendingStops.isNotEmpty) {
      final pending = _pendingStops.first;
      try {
        final id = pending.id;
        if (id == null) {
          pending.id = await _stopRepository.add(pending.snapshot);
        } else if (!await _stopRepository.save(
          pending.snapshot.copyWith(id: id),
        )) {
          throw StateError('Recorded stop no longer exists.');
        }
      } catch (_) {
        _stopSaveFailed.value = true;
        rethrow;
      }
      _pendingStops.remove(pending);
    }
    _stopSaveFailed.value = false;
  }

  void _resetStopPersistence() {
    _activeStop = null;
    _pendingStops.clear();
    _stopSaveFailed.value = false;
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
    final dbPoint = _queuePoint(point);
    await _flushIfFull();
    return dbPoint;
  }

  LocationPoint _queuePoint(LocationPoint point) {
    if (_currentTripId == null) {
      throw Exception('No active trip.');
    }

    final dbPoint = point.copyWith(tripId: _currentTripId);

    _pendingPoints.add(dbPoint);
    return dbPoint;
  }

  Future<void> _flushIfFull() async {
    if (_pendingPoints.length >= _batchSize) {
      await _flushBuffer();
    }
  }

  Future<void> savePoints(List<LocationPoint> points) async {
    if (points.isEmpty) return;

    await _locationRepository.savePoints(points);
  }

  Future<void> finishTrip({
    required LocationPoint endPoint,
    String? tripName,
    NavigationMetadata? navigation,
    RouteView savedRoute = RouteView.both,
  }) => _serialize(
    () => _finishTrip(
      endPoint: endPoint,
      tripName: tripName,
      navigation: navigation,
      savedRoute: savedRoute,
    ),
  );

  Future<void> _finishTrip({
    required LocationPoint endPoint,
    String? tripName,
    NavigationMetadata? navigation,
    required RouteView savedRoute,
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
    final legs = await _trips.getLegs(_currentTripId!);
    var endAt = endPoint.timestamp;
    if (legs.isNotEmpty) {
      final lastStart = legs.last.start;
      if (!endAt.isAfter(lastStart)) {
        endAt = lastStart.add(const Duration(milliseconds: 1));
      }
      if (route.isNotEmpty && route.last.timestamp.isAfter(endAt)) {
        endAt = route.last.timestamp;
      }
    }

    // Route points only. The table now also holds the fixes the filter threw
    // out, which are largely the noise and drift it exists to exclude, and
    // measuring across them would inflate every trip's distance.
    final statistics = TripStatisticsService().calculate(
      route.onRoute,
      excludeGaps: legs.isNotEmpty,
    );

    //----------------------------------------------------------
    // Update trip with end point, name, and calculated statistics
    //----------------------------------------------------------

    // Close whatever stop was still open. The trip ends at endPoint, so that
    // is where the stop ends too.
    final stop = _stopDetector?.finish(endAt);
    if (stop != null) _queueStopEvent(stop);
    await _flushPendingStops();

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
      total: startTime == null ? Duration.zero : endAt.difference(startTime),
      paused: _pauses.total,
      movingSeconds: statistics.movingDuration,
    );

    final finishedTrip = trip.copyWith(
      endTime: endAt,
      endLatitude: endPoint.latitude,
      endLongitude: endPoint.longitude,
      name: (tripName != null && tripName.isNotEmpty) ? tripName : trip.name,
      totalDistance: statistics.totalDistance,
      totalDuration: durations.totalSeconds,
      movingDuration: statistics.movingDuration,
      stopDuration: durations.stoppedSeconds,
      pausedDuration: durations.pausedSeconds,
      pointCount: statistics.pointCount,
      savedRoute: savedRoute,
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
    if (!await _tripRepository.finishTrip(finishedTrip)) {
      throw StateError('Trip no longer exists.');
    }

    //----------------------------------------------------------
    // Cleanup, only now that the trip is safely on disk
    //----------------------------------------------------------

    _flushTimer?.cancel();
    _flushTimer = null;
    _pendingPoints.clear();

    _currentTripId = null;
    _activeLeg = null;
    _lastLegFix = null;
    _pauses.reset();
    _filter = null;
    _stopDetector = null;
    _resetStopPersistence();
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
  Future<void> resumeInterruptedTrip(Trip trip) => _serialize(() async {
    if (isRecording) {
      throw StateError('A trip is already being recorded.');
    }

    final id = trip.id;
    if (id == null) {
      throw ArgumentError('Cannot resume a trip that was never saved.');
    }

    // A stop that was still open when the app died cannot be continued: the
    // detector holding it is gone, and nothing observed the interval since.
    // Closing it at its last known moment is the honest reading.
    await _closeOpenStops(id);
    final legs = await _trips.getLegs(id);
    final route = await _locationRepository.getTripRoute(id);
    _activeLeg = legs.lastOrNull;
    _lastLegFix = route.lastOrNull?.timestamp;
    _currentTripId = id;
    _isRecoveredTrip = true;

    _pauses.reset();

    _configurePipeline(tripId: id);
    _resetStopPersistence();
    _observedPoints = 0;

    _pendingPoints.clear();
    _routeSaveHealth.value = (failed: false, lastSavedAt: null);
    _startFlushTimer();
  });

  /// Closes an interrupted trip using only what was actually recorded.
  ///
  /// The end point is the last stored route point, so the trip ends where the
  /// recording really stopped. Nothing is invented to bridge the interruption.
  /// Returns false when there is nothing to close it with.
  Future<bool> finishInterruptedTrip(
    Trip trip, {
    RouteView savedRoute = RouteView.both,
  }) => _serialize(() async {
    if (isRecording) {
      throw StateError('A trip is already being recorded.');
    }

    final id = trip.id;
    if (id == null) return false;

    final route = await _locationRepository.getTripRoute(id);
    if (route.isEmpty) return false;

    await _closeOpenStops(id);

    // Adopt the trip just long enough to run the ordinary finish path, so an
    // interrupted trip is closed by exactly the same code — and the same
    // statistics — as any other.
    _currentTripId = id;
    _isRecoveredTrip = true;
    _pauses.reset();
    _stopDetector = null;
    _resetStopPersistence();
    _observedPoints = 0;
    _pendingPoints.clear();

    try {
      await _finishTrip(endPoint: route.last, savedRoute: savedRoute);
    } catch (_) {
      _currentTripId = null;
      rethrow;
    }
    return true;
  });

  /// Deletes an interrupted trip and everything recorded under it.
  ///
  /// Stops go with it through the foreign key; the route is removed
  /// explicitly. Other trips are untouched.
  Future<void> discardInterruptedTrip(int tripId) => _serialize(() async {
    if (tripId == _currentTripId) {
      throw StateError('Cannot discard the trip that is recording.');
    }
    await deleteTrip(tripId);
  });

  /// Abandons the recording in progress and deletes everything it collected.
  ///
  /// The same [deleteTrip] every other deletion goes through — a second
  /// removal path is how two of them end up disagreeing about what a stop or
  /// a route point belongs to. What is different here is only the order: the
  /// recorder lets go of the trip first, so nothing is still writing to rows
  /// that are about to disappear.
  ///
  /// Idempotent: discarding when nothing is recording does nothing.
  Future<void> discardCurrentTrip() => _serialize(() async {
    final tripId = _currentTripId;
    if (tripId == null) return;

    // Buffered points are dropped rather than flushed. They belong to a trip
    // the user has just said they do not want.
    _flushTimer?.cancel();
    _flushTimer = null;
    try {
      await _pointWrite;
    } catch (_) {
      // The rejected batch is back in the buffer and will be discarded too.
    }
    _pendingPoints.clear();

    _currentTripId = null;
    _activeLeg = null;
    _lastLegFix = null;
    _filter = null;
    _stopDetector = null;
    // Dropped rather than closed: the rows go with the trip through the
    // table's ON DELETE CASCADE, and closing one on the way out would be a
    // write to a row that is about to disappear.
    _resetStopPersistence();
    _observedPoints = 0;
    _isRecoveredTrip = false;
    _pauses.reset();

    await deleteTrip(tripId);
  });

  /// Drops every trace of the recording from memory, leaving the rows alone.
  ///
  /// What being killed does, and the only honest way for a test to produce an
  /// interrupted trip that really was recorded rather than assembled from DAO
  /// calls. Buffered points are flushed first, because a process that dies
  /// after a batch was committed is the case recovery has to handle; anything
  /// still in memory when it died was simply never written.
  /// Writes the buffered points out without ending the trip.
  ///
  /// Recording batches writes, so a test that records a handful of fixes and
  /// then reads the table would otherwise see nothing.
  @visibleForTesting
  Future<void> flushForTesting() => _flushBuffer();

  @visibleForTesting
  Future<void> flushStopsForTesting() => _serialize(_flushPendingStops);

  @visibleForTesting
  Future<void> abandonForTesting() => _serialize(() async {
    await _flushBuffer();
    await _flushPendingStops();

    _flushTimer?.cancel();
    _flushTimer = null;
    _pendingPoints.clear();

    _currentTripId = null;
    _activeLeg = null;
    _lastLegFix = null;
    _filter = null;
    _stopDetector = null;
    _resetStopPersistence();
    _observedPoints = 0;
    _isRecoveredTrip = false;
    _pauses.reset();
  });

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

  /// Clears completed history while preserving recoverable and active trips.
  Future<int> clearAllTrips() =>
      _tripRepository.deleteCompletedTrips(protectedTripId: _currentTripId);

  Future<String> exportTripJson(
    Trip trip,
    List<LocationPoint> points, {
    Map<int?, Vehicle>? vehicles,
  }) async {
    final id = trip.id!;
    final cars =
        vehicles ??
        {
          for (final vehicle in await VehicleDao().getAll())
            vehicle.id: vehicle,
        };
    final legs = await _trips.getLegs(id);
    return JsonExporter().export(
      tripName: trip.name.isEmpty ? 'Trip $id' : trip.name,
      points: points,
      trip: trip,
      vehicle: cars[trip.vehicleId],
      stops: await _stopRepository.forTrip(id),
      legs: legs,
      legVehicles: legs
          .map((leg) => cars[leg.vehicleId])
          .whereType<Vehicle>()
          .toSet(),
    );
  }

  /// Exports completed trips as JSON backups, GPX tracks and a CSV summary.
  /// Returns the directory path where files were saved.
  Future<String> exportAllTrips() async {
    final trips = await getTrips();

    if (trips.isEmpty) {
      throw Exception('No trips to export');
    }

    final documentsDirectory = await getApplicationDocumentsDirectory();
    final exportDirectory = Directory(
      '${documentsDirectory.path}/${TripExportFiles.bulkDirectoryPrefix}${DateTime.now().toIso8601String().replaceAll(':', '-')}',
    );

    if (!await exportDirectory.exists()) {
      await exportDirectory.create(recursive: true);
    }

    final vehicles = {
      for (final vehicle in await VehicleDao().getAll()) vehicle.id: vehicle,
    };
    for (final trip in trips) {
      final points = await _locationRepository.getTripRoute(trip.id!);
      final route = trip.savedRoute == RouteView.original
          ? points
          : points.onRoute;
      final name = trip.name.isNotEmpty ? trip.name : 'Trip ${trip.id}';
      final tripDir = await Directory(
        '${exportDirectory.path}/Trip_${trip.id}',
      ).create();

      if (route.isNotEmpty) {
        final gpxContent = await GPXExporter().export(
          tripName: name,
          points: route,
        );
        final gpxFile = File('${tripDir.path}/${TripExportFiles.gpx}');
        await gpxFile.writeAsString(gpxContent);
      }
      final jsonContent = await exportTripJson(
        trip,
        points,
        vehicles: vehicles,
      );
      final jsonFile = File('${tripDir.path}/${TripExportFiles.backup}');
      await jsonFile.writeAsString(jsonContent);
    }

    // Create a combined CSV file
    await _createCombinedCsv(exportDirectory, trips);

    return exportDirectory.path;
  }

  Future<void> _createCombinedCsv(Directory exportDir, List<Trip> trips) async {
    final csvFile = File('${exportDir.path}/${TripExportFiles.summary}');
    final buffer = StringBuffer();

    // CSV Header
    buffer.writeln(
      TripCsvColumn.values.map((column) => column.header).join(','),
    );

    for (final trip in trips) {
      final distanceKm = (trip.totalDistance ?? 0) / 1000;
      final totalMin = (trip.totalDuration ?? 0) / 60;
      final movingMin = (trip.movingDuration ?? 0) / 60;
      final stopMin = (trip.stopDuration ?? 0) / 60;
      final avgSpeedKmh = (trip.averageSpeed ?? 0) * 3.6;
      final maxSpeedKmh = (trip.maxSpeed ?? 0) * 3.6;
      // A name can come from an imported file. Force leading spreadsheet
      // formula markers to text before applying CSV quote escaping.
      final name = RegExp(r'^[\s\uFEFF]*[=+\-@＝＋－＠\t\r\n]').hasMatch(trip.name)
          ? "'${trip.name}"
          : trip.name;

      buffer.writeln(
        '${trip.id},'
        '"${name.replaceAll('"', '""')}",'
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

typedef RouteSaveHealth = ({bool failed, DateTime? lastSavedAt});

class _PendingStop {
  _PendingStop(this.snapshot);

  RecordedStop snapshot;
  int? id;
}
