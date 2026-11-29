import 'dart:async';
import 'dart:io';

import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/core/location/route_view.dart';
import 'package:car_tracker/database/dao/location_point_dao.dart';
import 'package:car_tracker/database/dao/stop_dao.dart';
import 'package:car_tracker/database/dao/trip_dao.dart';
import 'package:car_tracker/core/navigation/trip_type.dart';
import 'package:car_tracker/design/brand/arclo_brand.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/navigation_metadata.dart';
import 'package:car_tracker/models/recorded_stop.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/repository/location_repository.dart';
import 'package:car_tracker/repository/stop_repository.dart';
import 'package:car_tracker/repository/trip_repository.dart';
import 'package:car_tracker/services/export/gpx_exporter.dart';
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

  final List<LocationPoint> _pendingPoints = [];
  Future<void>? _pointWrite;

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

      // Recorded at the start rather than inferred at the end. A trip that
      // began under navigation is a navigation trip even if the user stopped
      // following the route halfway.
      type: type,
    );

    _currentTripId = await _tripRepository.startTrip(trip);

    _pauses.reset();

    _configurePipeline(tripId: _currentTripId!);
    _openStopId = null;
    _observedPoints = 0;
    _isRecoveredTrip = false;

    _pendingPoints.clear();
    _startFlushTimer();
  }

  /// Configures a new recording from the saved tracking preferences.
  void _configurePipeline({required int tripId}) {
    final settings = TrackingSettingsService.instance;

    _filter = LocationFilter(settings: settings.cachedFilterSettings);

    _stopDetector = StopDetector(
      tripId: tripId,
      stationarySpeed: settings.cachedTuning(TrackingParameter.stationarySpeed),
      movingSpeed: settings.cachedTuning(TrackingParameter.movingSpeed),
      minimumDriftTolerance: settings.cachedTuning(TrackingParameter.stopDrift),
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

    final result = filter.process(point);

    // Buffer every usable fix with its filter verdict so the user can choose
    // which route to keep when the recording ends.
    //
    // `savedPoint` deliberately keeps its old meaning — the fix that joined
    // the route — because the map, the distance and every statistic are built
    // from route membership, not from what happens to be in the table.
    LocationPoint? saved;
    if (result.isUsableObservation) {
      final stored = await savePoint(
        result.observation.copyWith(isFiltered: result.accepted ? 0 : 1),
      );
      if (result.accepted) saved = stored;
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
    RouteView savedRoute = RouteView.both,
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

    // Route points only. The table now also holds the fixes the filter threw
    // out, which are largely the noise and drift it exists to exclude, and
    // measuring across them would inflate every trip's distance.
    final statistics = TripStatisticsService().calculate(route.onRoute);

    //----------------------------------------------------------
    // Update trip with end point, name, and calculated statistics
    //----------------------------------------------------------

    // Close whatever stop was still open. The trip ends at endPoint, so that
    // is where the stop ends too.
    await _applyStopEvent(_stopDetector?.finish(endPoint.timestamp));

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
    _pauses.reset();
    _filter = null;
    _stopDetector = null;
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

    _configurePipeline(tripId: id);
    _openStopId = null;
    _observedPoints = 0;

    _pendingPoints.clear();
    _startFlushTimer();
  }

  /// Closes an interrupted trip using only what was actually recorded.
  ///
  /// The end point is the last stored route point, so the trip ends where the
  /// recording really stopped. Nothing is invented to bridge the interruption.
  /// Returns false when there is nothing to close it with.
  Future<bool> finishInterruptedTrip(
    Trip trip, {
    RouteView savedRoute = RouteView.both,
  }) async {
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
    _openStopId = null;
    _observedPoints = 0;
    _pendingPoints.clear();

    try {
      await finishTrip(endPoint: route.last, savedRoute: savedRoute);
    } catch (_) {
      _currentTripId = null;
      rethrow;
    }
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
  /// Writes the buffered points out without ending the trip.
  ///
  /// Recording batches writes, so a test that records a handful of fixes and
  /// then reads the table would otherwise see nothing.
  @visibleForTesting
  Future<void> flushForTesting() => _flushBuffer();

  @visibleForTesting
  Future<void> abandonForTesting() async {
    await _flushBuffer();

    _flushTimer?.cancel();
    _flushTimer = null;
    _pendingPoints.clear();

    _currentTripId = null;
    _filter = null;
    _stopDetector = null;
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
      // The route, not the raw record. An exported GPX is a track someone
      // will open in another tool and measure; the rejected fixes belong to
      // the app's own diagnostics, not to a track log.
      final route = (await _locationRepository.getTripRoute(trip.id!)).onRoute;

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
