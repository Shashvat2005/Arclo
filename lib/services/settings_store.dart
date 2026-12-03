import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/database/database_helper.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

/// Where a preference is kept.
///
/// Behind an interface because preferences decide what the app draws and how
/// it records: tests need to exercise every branch of that without a database,
/// and without writing into the running app's settings.
///
/// One implementation, shared by every settings service, so there is a single
/// place that knows how a preference reaches SQLite.
abstract class SettingsStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

/// The app's real store: the `app_settings` key/value table.
class DatabaseSettingsStore implements SettingsStore {
  const DatabaseSettingsStore();

  @override
  Future<String?> read(String key) async {
    try {
      final database = await DatabaseHelper.instance.database;
      final rows = await database.query(
        DatabaseConstants.appSettingsTable,
        columns: ['settingValue'],
        where: 'settingKey = ?',
        whereArgs: [key],
        limit: 1,
      );

      return rows.isEmpty ? null : rows.first['settingValue'] as String?;
    } catch (e) {
      // Never interpolates the value: one of these keys is an API key.
      debugPrint('Could not read setting $key (${e.runtimeType})');
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      final database = await DatabaseHelper.instance.database;
      await database.insert(
        DatabaseConstants.appSettingsTable,
        {'settingKey': key, 'settingValue': value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      debugPrint('Could not save setting $key (${e.runtimeType})');
    }
  }
}

/// A store that keeps settings in memory, for tests.
@visibleForTesting
class InMemorySettingsStore implements SettingsStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}
