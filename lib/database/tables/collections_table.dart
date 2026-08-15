import 'package:car_tracker/database/database_constants.dart';

class CollectionsTable {
  CollectionsTable._();

  static const String createTable =
      '''
    CREATE TABLE ${DatabaseConstants.collectionsTable} (
      ${DatabaseConstants.collectionId} INTEGER PRIMARY KEY AUTOINCREMENT,
      ${DatabaseConstants.collectionName} TEXT NOT NULL,
      ${DatabaseConstants.collectionCreatedAt} INTEGER NOT NULL,
      ${DatabaseConstants.collectionUpdatedAt} INTEGER NOT NULL
    );
  ''';
}

/// Join table linking trips to collections.
///
/// The composite primary key makes a duplicate membership impossible, and both
/// foreign keys cascade: deleting a trip clears its memberships, and deleting a
/// collection clears its memberships. Neither cascade can reach the Trips table
/// itself, so removing a collection never removes a trip.
class TripCollectionsTable {
  TripCollectionsTable._();

  static const String createTable =
      '''
    CREATE TABLE ${DatabaseConstants.tripCollectionsTable} (
      ${DatabaseConstants.tripCollectionTripId} INTEGER NOT NULL,
      ${DatabaseConstants.tripCollectionCollectionId} INTEGER NOT NULL,

      PRIMARY KEY (
        ${DatabaseConstants.tripCollectionTripId},
        ${DatabaseConstants.tripCollectionCollectionId}
      ),

      FOREIGN KEY (${DatabaseConstants.tripCollectionTripId})
        REFERENCES ${DatabaseConstants.tripsTable}(${DatabaseConstants.tripId})
        ON DELETE CASCADE,

      FOREIGN KEY (${DatabaseConstants.tripCollectionCollectionId})
        REFERENCES ${DatabaseConstants.collectionsTable}(${DatabaseConstants.collectionId})
        ON DELETE CASCADE
    );
  ''';
}
