import '../database/dao/trip_dao.dart';
import '../models/trip.dart';

class TripRepository {
  final TripDao _tripDao;

  TripRepository(this._tripDao);

  /// Starts a new trip.
  /// Returns the generated trip ID.
  Future<int> startTrip(Trip trip) async {
    return await _tripDao.insert(trip);
  }

  /// Finishes an existing trip.
  Future<bool> finishTrip(Trip trip) async {
    return await _tripDao.update(trip);
  }

  /// Persists changes to an existing trip.
  ///
  /// Same write as [finishTrip], named for metadata edits so callers do not
  /// have to pretend they are ending a recording.
  Future<bool> updateTrip(Trip trip) async {
    return await _tripDao.update(trip);
  }

  /// Permanently deletes a trip.
  Future<bool> deleteTrip(int tripId) async {
    return await _tripDao.delete(tripId);
  }

  /// Deletes all trips.
  Future<void> deleteAllTrips() async {
    return await _tripDao.deleteAll();
  }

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
