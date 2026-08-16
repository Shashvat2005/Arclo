import 'dart:async';
import 'dart:io';

import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/database/dao/location_point_dao.dart';
import 'package:car_tracker/database/dao/stop_dao.dart';
import 'package:car_tracker/database/dao/trip_dao.dart';
import 'package:car_tracker/models/location_point.dart';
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

  Future<void> startTrip({
    required String name,
    required LocationPoint startPoint,
    required int vehicleId,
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
    );

    _currentTripId = await _tripRepository.startTrip(trip);

    _pauses.reset();

    final settings = TrackingSettingsService.instance;
    _filter = LocationFilter(
      settings: settings.cachedAccuracyMode.filterSettings,
    );
    _stopDetector = StopDetector(
      tripId: _currentTripId!,
      minimumStopDuration: settings.cachedStopThreshold,
    );
    _openStopId = null;
    _observedPoints = 0;

    _pendingPoints.clear();

    _flushTimer?.cancel();

    _flushTimer = Timer.periodic(_flushInterval, (_) => _flushBuffer());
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
  }) async {
    //----------------------------------------------------------
    // Stop periodic flushing
    //----------------------------------------------------------

    _flushTimer?.cancel();

    //----------------------------------------------------------
    // Flush any remaining buffered points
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
      observedPointCount: _observedPoints,
      // Over the recording, to stay consistent with the duration above.
      averageSpeed: durations.averageSpeed(statistics.totalDistance),
      movingAverageSpeed: statistics.movingAverageSpeed,
      maxSpeed: statistics.maxSpeed,
      maxElevation: statistics.maxElevation,
      minElevation: statistics.minElevation,
    );

    //----------------------------------------------------------
    // Save
    //----------------------------------------------------------

    await _tripRepository.finishTrip(finishedTrip);

    //----------------------------------------------------------
    // Cleanup
    //----------------------------------------------------------

    _pendingPoints.clear();

    _currentTripId = null;
    _pauses.reset();
    _filter = null;
    _stopDetector = null;
    _openStopId = null;
    _observedPoints = 0;
  }

  Future<List<Trip>> getTrips() async {
    return await _tripRepository.getAllTrips();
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
      '${documentsDirectory.path}/CarTracker_Export_${DateTime.now().toIso8601String().replaceAll(':', '-')}',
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
