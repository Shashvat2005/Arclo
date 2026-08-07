import 'package:car_tracker/database/dao/location_point_dao.dart';
import 'package:car_tracker/database/dao/trip_dao.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/repository/location_repository.dart';
import 'package:car_tracker/repository/trip_repository.dart';

class TripService {
  TripService._();

  static final TripService instance = TripService._();

  final TripRepository _tripRepository = TripRepository(TripDao());

  final LocationRepository _locationRepository = LocationRepository(
    LocationPointDao(),
  );

  Future<int> startTrip({
    required String name,
    required int vehicleId,
    required LocationPoint startPoint,
  }) async {
    final trip = Trip(
      name: name,
      vehicleId: vehicleId,

      startTime: startPoint.timestamp,
      createdAt: DateTime.now(),

      startLatitude: startPoint.latitude,
      startLongitude: startPoint.longitude,
    );

    return await _tripRepository.startTrip(trip);
  }

  Future<void> savePoint(LocationPoint point) async {
    await _locationRepository.savePoints([point]);
  }

  Future<void> savePoints(List<LocationPoint> points) async {
    await _locationRepository.savePoints(points);
  }

  Future<void> finishTrip(Trip trip) async {
    await _tripRepository.finishTrip(trip);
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
}
