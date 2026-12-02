import '../database/dao/trip_dao.dart';
import '../models/trip.dart';
import '../models/trip_leg.dart';

class TripRepository {
  final TripDao _tripDao;

  TripRepository(this._tripDao);

  /// Starts a new trip.
  /// Returns the generated trip ID.
  Future<int> startTrip(Trip trip, {TripLeg? leg}) =>
      leg == null ? _tripDao.insert(trip) : _tripDao.insertWithLeg(trip, leg);

  /// Finishes an existing trip.
  Future<bool> finishTrip(Trip trip) async {
    return await _tripDao.finish(trip);
  }

  /// Persists changes to an existing trip.
  Future<bool> updateTrip(Trip trip) async {
    return await _tripDao.update(trip);
  }

  /// Permanently deletes a trip.
  Future<bool> deleteTrip(int tripId) async {
    return await _tripDao.delete(tripId);
  }

  Future<int> deleteCompletedTrips({int? protectedTripId}) =>
      _tripDao.deleteCompleted(protectedTripId: protectedTripId);

  /// Returns a trip by its ID.
  Future<Trip?> getTrip(int tripId) async {
    return await _tripDao.getById(tripId);
  }

  /// Returns all recorded trips.
  Future<List<Trip>> getAllTrips() async {
    return await _tripDao.getAll();
  }

  /// Returns all trips recorded with a specific vehicle.
  Future<List<Trip>> getTripsForVehicle(int vehicleId) async {
    return await _tripDao.getTripsForVehicle(vehicleId);
  }

  /// Returns the most recently started trip.
  Future<Trip?> getLatestTrip() async {
    return await _tripDao.getLatestTrip();
  }
}
