import 'package:sqflite/sqflite.dart';

abstract final class SavedPlacesTables {
  static const collections = 'PlaceCollections';
  static const places = 'SavedPlaces';
  static const favorites = 1;

  static Future<void> create(Database db) async {
    await db.execute('''
      CREATE TABLE $collections (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL COLLATE NOCASE UNIQUE,
        symbol TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE $places (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        collectionId INTEGER NOT NULL REFERENCES $collections (id) ON DELETE CASCADE,
        name TEXT NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        symbol TEXT,
        UNIQUE (collectionId, latitude, longitude)
      )
    ''');
    await db.insert(collections, {
      'id': favorites,
      'name': 'Favorites',
      'symbol': 'star',
    });
  }
}
