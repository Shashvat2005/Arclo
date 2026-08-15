import 'package:sqflite/sqflite.dart';

import '../../models/collection.dart';
import '../../models/trip.dart';
import '../database_constants.dart';
import 'base_dao.dart';
import 'dao.dart';

/// Collections and the trip↔collection join table.
///
/// Membership rows are managed here rather than on the Trip DAO because they
/// belong to neither entity alone.
class CollectionDao extends Dao implements BaseDao<Collection> {
  @override
  Future<int> insert(Collection collection) async {
    final database = await db;

    return await database.insert(
      DatabaseConstants.collectionsTable,
      collection.toMap()..remove(DatabaseConstants.collectionId),
    );
  }

  @override
  Future<bool> update(Collection collection) async {
    if (collection.id == null) return false;

    final database = await db;

    final rows = await database.update(
      DatabaseConstants.collectionsTable,
      collection.toMap(),
      where: '${DatabaseConstants.collectionId} = ?',
      whereArgs: [collection.id],
    );

    return rows > 0;
  }

  /// Deletes the collection only.
  ///
  /// Membership rows disappear through the join table's ON DELETE CASCADE; the
  /// trips themselves are never touched, because no cascade reaches them.
  @override
  Future<bool> delete(int id) async {
    final database = await db;

    final rows = await database.delete(
      DatabaseConstants.collectionsTable,
      where: '${DatabaseConstants.collectionId} = ?',
      whereArgs: [id],
    );

    return rows > 0;
  }

  @override
  Future<Collection?> getById(int id) async {
    final database = await db;

    final result = await database.query(
      DatabaseConstants.collectionsTable,
      where: '${DatabaseConstants.collectionId} = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (result.isEmpty) return null;

    return Collection.fromMap(result.first);
  }

  /// All collections with their trip counts, newest activity first.
  @override
  Future<List<Collection>> getAll() async {
    final database = await db;

    final result = await database.rawQuery('''
      SELECT c.*, COUNT(tc.${DatabaseConstants.tripCollectionTripId}) AS tripCount
      FROM ${DatabaseConstants.collectionsTable} c
      LEFT JOIN ${DatabaseConstants.tripCollectionsTable} tc
        ON tc.${DatabaseConstants.tripCollectionCollectionId} =
           c.${DatabaseConstants.collectionId}
      GROUP BY c.${DatabaseConstants.collectionId}
      ORDER BY c.${DatabaseConstants.collectionUpdatedAt} DESC
    ''');

    return result.map(Collection.fromMap).toList();
  }

  /// Adds a trip to a collection. Re-adding is a no-op thanks to the composite
  /// primary key and IGNORE conflict handling.
  Future<void> addTrip({required int tripId, required int collectionId}) async {
    final database = await db;

    await database.insert(DatabaseConstants.tripCollectionsTable, {
      DatabaseConstants.tripCollectionTripId: tripId,
      DatabaseConstants.tripCollectionCollectionId: collectionId,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);

    await _touch(collectionId);
  }

  /// Removes one membership. Other collections holding the same trip, and the
  /// trip itself, are unaffected.
  Future<void> removeTrip({
    required int tripId,
    required int collectionId,
  }) async {
    final database = await db;

    await database.delete(
      DatabaseConstants.tripCollectionsTable,
      where:
          '${DatabaseConstants.tripCollectionTripId} = ? AND '
          '${DatabaseConstants.tripCollectionCollectionId} = ?',
      whereArgs: [tripId, collectionId],
    );

    await _touch(collectionId);
  }

  /// Collection ids the trip currently belongs to.
  Future<List<int>> getCollectionIdsForTrip(int tripId) async {
    final database = await db;

    final result = await database.query(
      DatabaseConstants.tripCollectionsTable,
      columns: [DatabaseConstants.tripCollectionCollectionId],
      where: '${DatabaseConstants.tripCollectionTripId} = ?',
      whereArgs: [tripId],
    );

    return result
        .map((row) => row[DatabaseConstants.tripCollectionCollectionId] as int)
        .toList();
  }

  /// Trips inside a collection, newest first.
  Future<List<Trip>> getTripsInCollection(int collectionId) async {
    final database = await db;

    final result = await database.rawQuery(
      '''
      SELECT t.*
      FROM ${DatabaseConstants.tripsTable} t
      INNER JOIN ${DatabaseConstants.tripCollectionsTable} tc
        ON tc.${DatabaseConstants.tripCollectionTripId} =
           t.${DatabaseConstants.tripId}
      WHERE tc.${DatabaseConstants.tripCollectionCollectionId} = ?
      ORDER BY t.${DatabaseConstants.tripStartTime} DESC
      ''',
      [collectionId],
    );

    return result.map(Trip.fromMap).toList();
  }

  /// Clears every membership for a trip.
  ///
  /// The join table cascades on trip deletion, so this is only needed when a
  /// caller wants to empty memberships without deleting the trip.
  Future<void> removeAllForTrip(int tripId) async {
    final database = await db;

    await database.delete(
      DatabaseConstants.tripCollectionsTable,
      where: '${DatabaseConstants.tripCollectionTripId} = ?',
      whereArgs: [tripId],
    );
  }

  /// Bumps updatedAt so recently edited collections sort first.
  Future<void> _touch(int collectionId) async {
    final database = await db;

    await database.update(
      DatabaseConstants.collectionsTable,
      {
        DatabaseConstants.collectionUpdatedAt:
            DateTime.now().millisecondsSinceEpoch,
      },
      where: '${DatabaseConstants.collectionId} = ?',
      whereArgs: [collectionId],
    );
  }
}
