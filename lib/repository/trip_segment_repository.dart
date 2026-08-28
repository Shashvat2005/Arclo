import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/database/dao/trip_segment_dao.dart';
import 'package:car_tracker/models/trip_segment.dart';

class TripSegmentRepository {
  TripSegmentRepository(this._dao);

  final TripSegmentDao _dao;

  Future<int> add(TripSegment segment) => _dao.insert(segment);

  Future<bool> save(TripSegment segment) => _dao.update(segment);

  Future<List<TripSegment>> forTrip(int tripId) => _dao.forTrip(tripId);

  Future<TripSegment?> openSegment(int tripId) => _dao.openSegment(tripId);

  Future<Map<int, List<TravelMode>>> modesForTrips(Iterable<int> tripIds) =>
      _dao.modesForTrips(tripIds);

  Future<bool> remove(int id) => _dao.delete(id);
}
