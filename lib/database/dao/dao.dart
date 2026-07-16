import 'package:car_tracker/database/database_helper.dart';
import 'package:sqflite/sqflite.dart';

abstract class Dao {
  Future<Database> get db =>
      DatabaseHelper.instance.database;
}