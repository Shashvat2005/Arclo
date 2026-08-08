import 'dart:async';
import 'dart:io';

import 'package:car_tracker/database/dao/location_point_dao.dart';
import 'package:car_tracker/database/dao/trip_dao.dart';
import 'package:car_tracker/database/dao/vehicle_dao.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/repository/location_repository.dart';
import 'package:car_tracker/repository/trip_repository.dart';
import 'package:car_tracker/repository/vehicle_repository.dart';
import 'package:car_tracker/services/export/gpx_exporter.dart';
import 'package:car_tracker/services/export/json_exporter.dart';
import 'package:car_tracker/services/trip/trip_statistics_service.dart';
import 'package:path_provider/path_provider.dart';

class TripService {
  TripService._();

  static final TripService instance = TripService._();

  final TripRepository _tripRepository = TripRepository(TripDao());

  final LocationRepository _locationRepository = LocationRepository(LocationPointDao());

  final VehicleRepository _vehicleRepository = VehicleRepository(VehicleDao());

  final List<LocationPoint> _pendingPoints = [];

  Timer? _flushTimer;

  static const int _batchSize = 10;

  static const Duration _flushInterval = Duration(seconds: 5);

  int? _currentTripId;


  Future<void> _flushBuffer() async {

    if (_pendingPoints.isEmpty) {
      return;
    }

    final points =
        List<LocationPoint>.from(_pendingPoints);

    _pendingPoints.clear();

    try {

      await _locationRepository.savePoints(
        points,
      );

    } catch (e) {

      _pendingPoints.insertAll(
        0,
        points,
      );

      rethrow;
    }
  }

  Future<int> _getOrCreateDefaultVehicle() async {
    final vehicles = await _vehicleRepository.getAllVehicles();

    //----------------------------------------------------------
    // Default vehicle already exists
    //----------------------------------------------------------

    if (vehicles.isNotEmpty) {
      return vehicles.first.id!;
    }

    //----------------------------------------------------------
    // Create default vehicle
    //----------------------------------------------------------

    final defaultVehicle = Vehicle(
      name: 'My Car',
    );

    return await _vehicleRepository.addVehicle(
      defaultVehicle,
    );
  }

  Future<void> startTrip({
    required String name,
    required LocationPoint startPoint,
  }) async {
    final vehicleId = await _getOrCreateDefaultVehicle();

    final trip = Trip(
      name: name,
      vehicleId: vehicleId,

      startTime: startPoint.timestamp,
      createdAt: DateTime.now(),

      startLatitude: startPoint.latitude,
      startLongitude: startPoint.longitude,
    );

    _currentTripId =
        await _tripRepository.startTrip(trip);

    _pendingPoints.clear();

    _flushTimer?.cancel();

    _flushTimer = Timer.periodic(
      _flushInterval,
      (_) => _flushBuffer(),
    );
  }

  Future<LocationPoint> savePoint(LocationPoint point) async {
    if (_currentTripId == null) {
      throw Exception('No active trip.');
    }

    final dbPoint = point.copyWith(
      tripId: _currentTripId,
    );

    _pendingPoints.add(dbPoint);

    if (_pendingPoints.length >= _batchSize) {
      await _flushBuffer();
    }

    return dbPoint;
  }

  Future<void> savePoints(
    List<LocationPoint> points,
  ) async {

    if (points.isEmpty) return;

    await _locationRepository.savePoints(
      points,
    );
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

    final trip = await _tripRepository.getTrip(
      _currentTripId!,
    );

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

    final finishedTrip = trip.copyWith(
      endTime: endPoint.timestamp,
      endLatitude: endPoint.latitude,
      endLongitude: endPoint.longitude,
      name: (tripName != null && tripName.isNotEmpty) ? tripName : trip.name,
      totalDistance: statistics.totalDistance,
      totalDuration: statistics.totalDuration,
      movingDuration: statistics.movingDuration,
      stopDuration: statistics.stopDuration,
      averageSpeed: statistics.averageSpeed,
      movingAverageSpeed: statistics.movingAverageSpeed,
      maxSpeed: statistics.maxSpeed,
      maxElevation: statistics.maxElevation,
      minElevation: statistics.minElevation,
      pointCount: statistics.pointCount,
    );

    //----------------------------------------------------------
    // Save
    //----------------------------------------------------------

    await _tripRepository.finishTrip(
      finishedTrip,
    );

    //----------------------------------------------------------
    // Cleanup
    //----------------------------------------------------------

    _pendingPoints.clear();

    _currentTripId = null;
  }

  Future<List<Trip>> getTrips() async {
    return await _tripRepository.getAllTrips();
  }

  Future<List<LocationPoint>> getRoute(
    int tripId,
  ) async {
    return await _locationRepository.getTripRoute(
      tripId,
    );
  }

  Future<void> deleteTrip(
    int tripId,
  ) async {
    await _locationRepository.deleteTripRoute(
      tripId,
    );

    await _tripRepository.deleteTrip(
      tripId,
    );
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
