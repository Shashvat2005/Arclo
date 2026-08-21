import 'package:car_tracker/database/dao/dao.dart';
import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/models/offline_map.dart';

/// Reads and writes the offline map registry.
///
/// Rows only — the archives themselves are files, and nothing here ever opens
/// one. That separation is what lets the library screen list a hundred maps
/// without touching a hundred gigabytes.
class OfflineMapDao extends Dao {
  Future<int> insert(OfflineMap map) async {
    final database = await db;
    final values = map.toMap()..remove(DatabaseConstants.offlineMapId);

    return database.insert(DatabaseConstants.offlineMapsTable, values);
  }

  Future<List<OfflineMap>> getAll() async {
    final database = await db;
    final rows = await database.query(
      DatabaseConstants.offlineMapsTable,
      orderBy: '${DatabaseConstants.offlineMapCreatedAt} DESC',
    );

    return rows.map(OfflineMap.fromMap).toList();
  }

  Future<OfflineMap?> getById(int id) async {
    final database = await db;
    final rows = await database.query(
      DatabaseConstants.offlineMapsTable,
      where: '${DatabaseConstants.offlineMapId} = ?',
      whereArgs: [id],
      limit: 1,
    );

    return rows.isEmpty ? null : OfflineMap.fromMap(rows.first);
  }

  /// Whether this archive is already registered.
  ///
  /// The path is unique in the schema, so this is the check that turns a
  /// duplicate import into a message rather than a constraint violation.
  Future<OfflineMap?> getByPath(String path) async {
    final database = await db;
    final rows = await database.query(
      DatabaseConstants.offlineMapsTable,
      where: '${DatabaseConstants.offlineMapPath} = ?',
      whereArgs: [path],
      limit: 1,
    );

    return rows.isEmpty ? null : OfflineMap.fromMap(rows.first);
  }

  Future<void> rename(int id, String name) async {
    final database = await db;
    await database.update(
      DatabaseConstants.offlineMapsTable,
      {DatabaseConstants.offlineMapName: name},
      where: '${DatabaseConstants.offlineMapId} = ?',
      whereArgs: [id],
    );
  }

  /// Records which style a vector archive should be drawn with.
  ///
  /// Both are written together, and setting one clears the other: a map is
  /// drawn with a bundled style or with the user's own, never with a stale
  /// remnant of whichever was chosen first.
  Future<void> setStyle(int id, {String? styleId, String? styleJson}) async {
    final database = await db;
    await database.update(
      DatabaseConstants.offlineMapsTable,
      {
        DatabaseConstants.offlineMapStyleId: styleId,
        DatabaseConstants.offlineMapStyleJson: styleJson,
      },
      where: '${DatabaseConstants.offlineMapId} = ?',
      whereArgs: [id],
    );
  }

  Future<void> setStatus(int id, OfflineMapStatus status) async {
    final database = await db;
    await database.update(
      DatabaseConstants.offlineMapsTable,
      {DatabaseConstants.offlineMapStatus: status.name},
      where: '${DatabaseConstants.offlineMapId} = ?',
      whereArgs: [id],
    );
  }

  Future<void> delete(int id) async {
    final database = await db;
    await database.delete(
      DatabaseConstants.offlineMapsTable,
      where: '${DatabaseConstants.offlineMapId} = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteAll() async {
    final database = await db;
    await database.delete(DatabaseConstants.offlineMapsTable);
  }
}
