import '../database/dao/location_point_dao.dart';
import '../models/location_point.dart';

class LocationRepository {
  final LocationPointDao _locationPointDao;

  LocationRepository(this._locationPointDao);

  /// Saves a single location point.
  Future<int> savePoint(LocationPoint point) async {
    return await _locationPointDao.insert(point);
  }

  /// Saves multiple location points efficiently.
  /// Returns the number of points saved.
  Future<void> savePoints(List<LocationPoint> points) async {
    await _locationPointDao.insertBatch(points);
  }

  /// Returns the complete recorded route for a trip.
  Future<List<LocationPoint>> getTripRoute(int tripId) async {
    return await _locationPointDao.getByTripId(tripId);
  }

  /// Returns the number of recorded GPS points.
  Future<int> getPointCount(int tripId) async {
    return await _locationPointDao.getPointCount(tripId);
  }

  /// Deletes every recorded point for a trip.
  Future<bool> deleteTripRoute(int tripId) async {
    return await _locationPointDao.deleteByTripId(tripId);
  }

  /// Deletes all location points.
  Future<void> deleteAllPoints() async {
    return await _locationPointDao.deleteAll();
  }
}
