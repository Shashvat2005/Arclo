import 'package:car_tracker/database/database_constants.dart';

/// A user-created group of trips.
///
/// Membership lives in the TripCollections join table rather than on [Trip], so
/// a trip can belong to any number of collections.
class Collection {
  const Collection({
    this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    this.tripCount = 0,
  });

  final int? id;
  final String name;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Number of trips in this collection.
  ///
  /// Populated by queries that join the membership table; defaults to 0 and is
  /// never persisted, since it is derived.
  final int tripCount;

  Map<String, dynamic> toMap() {
    return {
      DatabaseConstants.collectionId: id,
      DatabaseConstants.collectionName: name,
      DatabaseConstants.collectionCreatedAt: createdAt.millisecondsSinceEpoch,
      DatabaseConstants.collectionUpdatedAt: updatedAt.millisecondsSinceEpoch,
    };
  }

  factory Collection.fromMap(Map<String, dynamic> map) {
    return Collection(
      id: map[DatabaseConstants.collectionId] as int?,
      name: map[DatabaseConstants.collectionName] as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map[DatabaseConstants.collectionCreatedAt] as int,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        map[DatabaseConstants.collectionUpdatedAt] as int,
      ),
      tripCount: (map['tripCount'] as int?) ?? 0,
    );
  }

  Collection copyWith({
    int? id,
    String? name,
    DateTime? createdAt,
    DateTime? updatedAt,
    int? tripCount,
  }) {
    return Collection(
      id: id ?? this.id,
      name: name ?? this.name,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      tripCount: tripCount ?? this.tripCount,
    );
  }
}
