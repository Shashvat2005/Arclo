import 'dart:io';

import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Points sqflite at a database directory belonging to this test file alone,
/// and clears it.
///
/// `DatabaseHelper` opens one fixed filename under the platform's database
/// directory, so every test file that goes through it would otherwise share a
/// single file. `flutter test` runs files concurrently, which turns that into
/// one file being deleted underneath another file's queries — a suite that
/// passes one run and fails the next. Giving each file its own directory
/// removes the race rather than hiding it behind retries.
///
/// [name] should be unique per test file.
Future<void> useIsolatedDatabase(String name) async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final directory = Directory(
    join(Directory.current.path, '.dart_tool', 'test_databases', name),
  );

  if (directory.existsSync()) {
    directory.deleteSync(recursive: true);
  }
  directory.createSync(recursive: true);

  await databaseFactory.setDatabasesPath(directory.path);
}
