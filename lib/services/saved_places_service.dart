import 'package:car_tracker/database/database_helper.dart';
import 'package:car_tracker/database/tables/saved_places_tables.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:sqflite/sqflite.dart';

enum PlaceSymbol {
  pin('Pin'),
  star('Star'),
  home('Home'),
  work('Work'),
  food('Food'),
  coffee('Coffee'),
  park('Park'),
  train('Train'),
  flag('Flag');

  const PlaceSymbol(this.label);
  final String label;

  static PlaceSymbol fromName(Object? name) =>
      values.where((symbol) => symbol.name == name).firstOrNull ?? pin;
}

typedef PlaceCollection = ({int id, String name, PlaceSymbol symbol});
typedef SavedPlace = ({
  int id,
  int collectionId,
  String name,
  LatLng coordinate,
  PlaceSymbol? symbol,
});

class SavedPlacesService extends ChangeNotifier {
  SavedPlacesService({SettingsStore store = const DatabaseSettingsStore()})
    : _store = store;

  static final instance = SavedPlacesService();
  static const favoritesId = SavedPlacesTables.favorites;
  static const _visibilityKey = 'savedPlaceMarkers';
  final SettingsStore _store;
  Future<void>? _loading;
  bool _visible = true;
  List<PlaceCollection> _collections = const [];
  List<SavedPlace> _places = const [];

  bool get visible => _visible;
  List<PlaceCollection> get collections => _collections;
  List<SavedPlace> get places => _places;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      _visible = await _store.read(_visibilityKey) != 'false';
      await _refresh();
    } catch (_) {
      _loading = null;
      rethrow;
    }
  }

  Future<void> _refresh() async {
    final database = await DatabaseHelper.instance.database;
    final (collections, places) = await database.transaction(
      (txn) async => (
        await txn.query(
          SavedPlacesTables.collections,
          orderBy: 'id != $favoritesId, name COLLATE NOCASE',
        ),
        await txn.query(
          SavedPlacesTables.places,
          orderBy: 'name COLLATE NOCASE',
        ),
      ),
    );
    _collections = List.unmodifiable([
      for (final row in collections)
        (
          id: row['id'] as int,
          name: row['name'] as String,
          symbol: PlaceSymbol.fromName(row['symbol']),
        ),
    ]);
    _places = List.unmodifiable([
      for (final row in places)
        (
          id: row['id'] as int,
          collectionId: row['collectionId'] as int,
          name: row['name'] as String,
          coordinate: LatLng(
            (row['latitude'] as num).toDouble(),
            (row['longitude'] as num).toDouble(),
          ),
          symbol: row['symbol'] == null
              ? null
              : PlaceSymbol.fromName(row['symbol']),
        ),
    ]);
    notifyListeners();
  }

  Future<void> setVisible(bool visible) async {
    await load();
    await _store.write(_visibilityKey, visible.toString());
    _visible = visible;
    notifyListeners();
  }

  Future<int> saveCollection(String name, PlaceSymbol symbol, {int? id}) async {
    await load();
    final database = await DatabaseHelper.instance.database;
    final values = {'name': _name(name), 'symbol': symbol.name};
    if (id == favoritesId) values['name'] = 'Favorites';
    if (id == null) {
      final created = await database.insert(
        SavedPlacesTables.collections,
        values,
      );
      await _refresh();
      return created;
    }
    await database.update(
      SavedPlacesTables.collections,
      values,
      where: 'id = ?',
      whereArgs: [id],
    );
    await _refresh();
    return id;
  }

  Future<void> deleteCollection(int id) async {
    if (id == favoritesId) throw StateError('Favorites cannot be deleted.');
    await load();
    final database = await DatabaseHelper.instance.database;
    await database.delete(
      SavedPlacesTables.collections,
      where: 'id = ?',
      whereArgs: [id],
    );
    await _refresh();
  }

  Future<void> savePlace({
    int? id,
    required int collectionId,
    required String name,
    required LatLng coordinate,
    required PlaceSymbol? symbol,
  }) async {
    if (!coordinate.latitude.isFinite ||
        !coordinate.longitude.isFinite ||
        coordinate.latitude.abs() > 90 ||
        coordinate.longitude.abs() > 180) {
      throw ArgumentError('Invalid coordinates.');
    }
    await load();
    final database = await DatabaseHelper.instance.database;
    final values = {
      'collectionId': collectionId,
      'name': _name(name),
      'latitude': coordinate.latitude,
      'longitude': coordinate.longitude,
      'symbol': symbol?.name,
    };
    if (id == null) {
      await database.transaction((txn) async {
        final existing = await txn.query(
          SavedPlacesTables.places,
          columns: ['id'],
          where: 'collectionId = ? AND latitude = ? AND longitude = ?',
          whereArgs: [collectionId, coordinate.latitude, coordinate.longitude],
        );
        if (existing.isEmpty) {
          await txn.insert(
            SavedPlacesTables.places,
            values,
            conflictAlgorithm: ConflictAlgorithm.abort,
          );
        } else {
          await txn.update(
            SavedPlacesTables.places,
            values,
            where: 'id = ?',
            whereArgs: [existing.single['id']],
          );
        }
      });
    } else {
      await database.update(
        SavedPlacesTables.places,
        values,
        where: 'id = ?',
        whereArgs: [id],
      );
    }
    await _refresh();
  }

  Future<void> deletePlace(int id) async {
    await load();
    final database = await DatabaseHelper.instance.database;
    await database.delete(
      SavedPlacesTables.places,
      where: 'id = ?',
      whereArgs: [id],
    );
    await _refresh();
  }

  String _name(String value) {
    final name = value.trim();
    if (name.isEmpty || name.length > 80) {
      throw ArgumentError('Enter a name up to 80 characters.');
    }
    return name;
  }
}
