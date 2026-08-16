import 'package:car_tracker/database/dao/stop_dao.dart';
import 'package:car_tracker/models/recorded_stop.dart';

class StopRepository {
  StopRepository(this._dao);

  final StopDao _dao;

  Future<int> add(RecordedStop stop) => _dao.insert(stop);

  Future<bool> save(RecordedStop stop) => _dao.update(stop);

  Future<List<RecordedStop>> forTrip(int tripId) => _dao.forTrip(tripId);

  Future<bool> remove(int id) => _dao.delete(id);
}
