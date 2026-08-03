import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/database/database_helper.dart';
import 'package:sqflite/sqflite.dart';

class UserProfileService {
  UserProfileService._();

  static final UserProfileService instance = UserProfileService._();

  static const _nameKey = 'user_name';

  Future<String?> loadName() async {
    final database = await DatabaseHelper.instance.database;
    final rows = await database.query(
      DatabaseConstants.appSettingsTable,
      columns: ['settingValue'],
      where: 'settingKey = ?',
      whereArgs: [_nameKey],
      limit: 1,
    );

    return rows.isEmpty ? null : rows.first['settingValue'] as String?;
  }

  Future<void> saveName(String name) async {
    final normalizedName = name.trim();
    if (normalizedName.isEmpty) {
      throw ArgumentError.value(name, 'name', 'must not be empty');
    }

    final database = await DatabaseHelper.instance.database;
    await database.insert(
      DatabaseConstants.appSettingsTable,
      {'settingKey': _nameKey, 'settingValue': normalizedName},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
