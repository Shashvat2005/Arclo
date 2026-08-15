import 'package:car_tracker/database/dao/collection_dao.dart';
import 'package:car_tracker/models/collection.dart';
import 'package:car_tracker/models/trip.dart';

/// Collection reads and writes, keeping SQL out of services and widgets.
class CollectionRepository {
  const CollectionRepository(this._dao);

  final CollectionDao _dao;

  /// Maximum characters accepted for a collection name.
  static const int maxNameLength = 60;

  Future<List<Collection>> getAllCollections() => _dao.getAll();

  Future<Collection?> getCollection(int id) => _dao.getById(id);

  /// Creates a collection. Returns null when [name] is blank.
  Future<int?> createCollection(String name) async {
    final cleaned = normalizeName(name);
    if (cleaned == null) return null;

    final now = DateTime.now();
    return _dao.insert(
      Collection(name: cleaned, createdAt: now, updatedAt: now),
    );
  }

  /// Renames a collection. Returns false when [name] is blank or unknown.
  Future<bool> renameCollection(int id, String name) async {
    final cleaned = normalizeName(name);
    if (cleaned == null) return false;

    final existing = await _dao.getById(id);
    if (existing == null) return false;

    return _dao.update(
      existing.copyWith(name: cleaned, updatedAt: DateTime.now()),
    );
  }

  /// Deletes the collection and its memberships. Trips are left untouched.
  Future<bool> deleteCollection(int id) => _dao.delete(id);

  Future<void> addTripToCollection({
    required int tripId,
    required int collectionId,
  }) => _dao.addTrip(tripId: tripId, collectionId: collectionId);

  Future<void> removeTripFromCollection({
    required int tripId,
    required int collectionId,
  }) => _dao.removeTrip(tripId: tripId, collectionId: collectionId);

  Future<List<int>> getCollectionIdsForTrip(int tripId) =>
      _dao.getCollectionIdsForTrip(tripId);

  Future<List<Trip>> getTripsInCollection(int collectionId) =>
      _dao.getTripsInCollection(collectionId);

  /// Applies a whole membership selection in one go, adding and removing only
  /// what changed so untouched collections keep their updatedAt.
  Future<void> setCollectionsForTrip({
    required int tripId,
    required Set<int> collectionIds,
  }) async {
    final current = (await _dao.getCollectionIdsForTrip(tripId)).toSet();

    for (final id in collectionIds.difference(current)) {
      await _dao.addTrip(tripId: tripId, collectionId: id);
    }
    for (final id in current.difference(collectionIds)) {
      await _dao.removeTrip(tripId: tripId, collectionId: id);
    }
  }

  /// Trims a name and rejects blanks. Returns null when unusable.
  static String? normalizeName(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return null;
    return cleaned.length > maxNameLength
        ? cleaned.substring(0, maxNameLength)
        : cleaned;
  }
}
