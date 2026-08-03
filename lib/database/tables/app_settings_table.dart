import 'package:car_tracker/database/database_constants.dart';

class AppSettingsTable {
  AppSettingsTable._();

  static const String createTable =
      '''
    CREATE TABLE ${DatabaseConstants.appSettingsTable} (
      settingKey TEXT PRIMARY KEY,
      settingValue TEXT NOT NULL
    );
  ''';
}
