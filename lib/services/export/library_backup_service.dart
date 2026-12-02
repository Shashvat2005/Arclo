import 'dart:convert';
import 'dart:io';

import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/database/database_helper.dart';
import 'package:car_tracker/services/export/trip_export_files.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

/// A portable snapshot of the trip library, including vehicles without trips.
class LibraryBackupService {
  const LibraryBackupService();

  static const _format = 'arclo-library';
  // Parent rows precede their dependents. Restore deletes in reverse order.
  static const _tables = [
    DatabaseConstants.vehiclesTable,
    DatabaseConstants.collectionsTable,
    DatabaseConstants.tripsTable,
    DatabaseConstants.locationPointsTable,
    DatabaseConstants.stopsTable,
    DatabaseConstants.tripSegmentsTable,
    DatabaseConstants.tripCollectionsTable,
    DatabaseConstants.fuelEntriesTable,
    DatabaseConstants.odometerReadingsTable,
  ];

  Future<File> exportBackup() async {
    _requireIdle();
    final db = await DatabaseHelper.instance.database;
    final snapshot = await db.transaction((txn) async {
      _requireIdle();
      return {for (final table in _tables) table: await txn.query(table)};
    });

    final documents = await getApplicationDocumentsDirectory();
    final directory = await Directory(
      path.join(documents.path, TripExportFiles.libraryBackupDirectory),
    ).create(recursive: true);
    final timestamp = DateTime.now().toUtc().toIso8601String().replaceAll(
      ':',
      '-',
    );
    final file = File(
      path.join(directory.path, 'Arclo-backup-$timestamp.json'),
    );
    final pending = File('${file.path}.partial');
    try {
      await pending.writeAsString(
        jsonEncode({'format': _format, 'version': 1, 'tables': snapshot}),
      );
      return await pending.rename(file.path);
    } finally {
      if (await pending.exists()) await pending.delete();
    }
  }

  Future<void> restoreBackup(String contents) async {
    _requireIdle();
    final payload = jsonDecode(contents);
    if (payload is! Map ||
        payload['format'] != _format ||
        payload['version'] != 1 ||
        payload['tables'] is! Map) {
      throw const FormatException('Choose an Arclo library backup.');
    }
    final tables = payload['tables'] as Map;
    if (!_tables.every((table) => tables[table] is List)) {
      throw const FormatException('This backup is incomplete.');
    }

    final db = await DatabaseHelper.instance.database;
    await db.transaction((txn) async {
      _requireIdle();
      final batch = txn.batch();
      for (final table in _tables.reversed) {
        batch.delete(table);
      }
      for (final table in _tables) {
        final schema = await txn.rawQuery('PRAGMA table_info($table)');
        final columns = schema.map((column) => column['name']).toSet();
        for (final row in tables[table] as List) {
          if (row is! Map<String, dynamic> ||
              row.isEmpty ||
              !row.keys.every(columns.contains) ||
              row.values.any(
                (value) =>
                    value != null &&
                    value is! String &&
                    value is! int &&
                    (value is! double || !value.isFinite),
              )) {
            throw const FormatException('This backup contains invalid data.');
          }
          batch.insert(table, row);
        }
      }
      await batch.commit(noResult: true);
    });
  }

  void _requireIdle() {
    if (TripService.instance.isRecording) {
      throw StateError('Save or discard the current trip first.');
    }
  }
}
