import 'dart:io';
import 'dart:isolate';

import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/database/database_helper.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/services/export/library_backup_service.dart';
import 'package:car_tracker/services/export/trip_export_files.dart';
import 'package:car_tracker/services/import/trip_import_file.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

typedef TripImportResult = ({
  int imported,
  int routesAdded,
  int duplicates,
  List<String> failures,
});

typedef TripImportFile = ({String name, Future<String> Function() read});

// Keep the isolate closure separate from the picker handles and their readers.
Future<List<TripImportEntry>> _parseInBackground(
  String name,
  String contents,
) => Isolate.run(() => parseTripImportFile(name, contents));

/// Imports completed trips without involving the live recording pipeline.
class TripImportService extends ChangeNotifier {
  Future<void> restoreLibraryBackup(String contents) async {
    await const LibraryBackupService().restoreBackup(contents);
    notifyListeners();
  }

  TripImportService._();

  static final instance = TripImportService._();
  static const _vehicleName = 'Imported Trips';

  /// The CSV supplies dates and totals first. JSON then adds the route with
  /// the most detail available. Matching GPX files are skipped as duplicates.
  Future<TripImportResult> importFiles(List<TripImportFile> files) =>
      _importFiles(files);

  /// Reads the root CSV and each trip's preferred file from an export folder.
  Future<TripImportResult> importExportFolder(Directory folder) async {
    final files = <TripImportFile>[];

    void addFile(File file) {
      files.add((
        name: path.relative(file.path, from: folder.path),
        read: file.readAsString,
      ));
    }

    await for (final entry in folder.list(followLinks: false)) {
      if (entry is File &&
          path.basename(entry.path) == TripExportFiles.summary) {
        addFile(entry);
      }
      if (entry is Directory) {
        for (final name in [
          TripExportFiles.backup,
          TripExportFiles.legacyRoute,
          TripExportFiles.gpx,
        ]) {
          final location = path.join(entry.path, name);
          if (await FileSystemEntity.type(location, followLinks: false) ==
              FileSystemEntityType.file) {
            addFile(File(location));
            break;
          }
        }
      }
    }
    if (files.isEmpty) {
      return (
        imported: 0,
        routesAdded: 0,
        duplicates: 0,
        failures: const ['Choose the folder created by Export Data.'],
      );
    }
    return _importFiles(files, isExportFolder: true);
  }

  Future<TripImportResult> _importFiles(
    List<TripImportFile> files, {
    bool isExportFolder = false,
  }) async {
    const order = {'.csv': 0, '.json': 1, '.gpx': 2};
    int rank(TripImportFile file) {
      if (path.basename(file.name) == TripExportFiles.backup) return -1;
      return order[path.extension(file.name).toLowerCase()] ?? 3;
    }

    final sorted = [...files]..sort((a, b) => rank(a).compareTo(rank(b)));
    var imported = 0;
    var routesAdded = 0;
    var duplicates = 0;
    final failures = <String>[];
    final restoredIds = <int>{};

    for (final file in sorted) {
      final label = file.name;
      if (rank(file) == 3) {
        failures.add('$label — Choose a GPX, JSON, or CSV export.');
        continue;
      }

      final String contents;
      try {
        contents = await file.read();
      } catch (error) {
        debugPrint('Could not read trip file (${error.runtimeType})');
        failures.add('$label — Could not read the file.');
        continue;
      }

      try {
        final entries = await _parseInBackground(label, contents);
        final database = await DatabaseHelper.instance.database;
        final outcomes = await database.transaction((txn) async {
          return [
            for (final entry in entries)
              if (!(isExportFolder &&
                  rank(file) == 0 &&
                  restoredIds.contains(entry.trip.id)))
                await _save(txn, entry),
          ];
        });
        if (isExportFolder) {
          restoredIds.addAll([
            for (final entry in entries)
              if (entry.backup != null && entry.trip.id != null) entry.trip.id!,
          ]);
        }
        for (final outcome in outcomes) {
          switch (outcome) {
            case _Outcome.imported:
              imported++;
            case _Outcome.routeAdded:
              routesAdded++;
            case _Outcome.duplicate:
              duplicates++;
          }
        }
      } on FormatException catch (error) {
        failures.add('$label — ${error.message}');
      } catch (error) {
        debugPrint('Trip import failed (${error.runtimeType})');
        failures.add('$label — Could not save the trips.');
      }
    }

    if (imported > 0 || routesAdded > 0) notifyListeners();
    return (
      imported: imported,
      routesAdded: routesAdded,
      duplicates: duplicates,
      failures: List<String>.unmodifiable(failures),
    );
  }

  Future<_Outcome> _save(Transaction txn, TripImportEntry entry) async {
    final trip = entry.trip;
    final hasRoute = entry.points.isNotEmpty;
    final backup = entry.backup;
    final int? summary;
    if (backup != null) {
      final match = await _findBackupMatch(txn, trip);
      if (match != null && (!hasRoute || match.hasRoute)) {
        return _Outcome.duplicate;
      }
      summary = match?.id;
    } else {
      if (hasRoute
          ? await _hasRoute(txn, entry)
          : await _hasSummary(txn, trip)) {
        return _Outcome.duplicate;
      }
      summary = hasRoute ? await _findSummaryForRoute(txn, trip) : null;
    }

    final int tripId;
    final mappedVehicles = <int, int>{};
    if (backup != null) {
      for (final car in backup.legVehicles.entries) {
        mappedVehicles[car.key] = await _importVehicle(txn, car.value);
      }
    }
    if (summary == null || backup != null) {
      final int? vehicleId;
      if (backup != null && backup.legs.isNotEmpty) {
        final initialCar = backup.legs
            .map((leg) => leg.vehicleId)
            .whereType<int>()
            .firstOrNull;
        vehicleId = mappedVehicles[initialCar];
      } else {
        vehicleId = backup != null && trip.vehicleId == null
            ? null
            : await _importVehicle(txn, backup?.vehicle);
      }
      final values =
          trip
              .copyWith(vehicleId: vehicleId, clearVehicle: vehicleId == null)
              .toMap()
            ..remove(DatabaseConstants.tripId);
      if (summary == null) {
        tripId = await txn.insert(DatabaseConstants.tripsTable, values);
      } else {
        tripId = summary;
        await txn.update(
          DatabaseConstants.tripsTable,
          values,
          where: '${DatabaseConstants.tripId} = ?',
          whereArgs: [tripId],
        );
      }
    } else {
      tripId = summary;
      await txn.update(
        DatabaseConstants.tripsTable,
        {
          DatabaseConstants.tripStartLatitude: trip.startLatitude,
          DatabaseConstants.tripStartLongitude: trip.startLongitude,
          DatabaseConstants.tripEndLatitude: trip.endLatitude,
          DatabaseConstants.tripEndLongitude: trip.endLongitude,
          DatabaseConstants.tripPointCount: trip.pointCount,
        },
        where: '${DatabaseConstants.tripId} = ?',
        whereArgs: [tripId],
      );
    }

    if (hasRoute ||
        (backup?.stops.isNotEmpty ?? false) ||
        (backup?.legs.isNotEmpty ?? false)) {
      final batch = txn.batch();
      for (final point in entry.points) {
        batch.insert(
          DatabaseConstants.locationPointsTable,
          point.copyWith(tripId: tripId).toMap(),
        );
      }
      for (final stop in backup?.stops ?? const []) {
        batch.insert(
          DatabaseConstants.stopsTable,
          stop.toMap()
            ..remove(DatabaseConstants.stopId)
            ..[DatabaseConstants.stopTripId] = tripId,
        );
      }
      if (backup != null && backup.legs.isNotEmpty) {
        batch.delete(
          DatabaseConstants.tripSegmentsTable,
          where: '${DatabaseConstants.tripSegmentTripId} = ?',
          whereArgs: [tripId],
        );
        for (final leg in backup.legs) {
          batch.insert(
            DatabaseConstants.tripSegmentsTable,
            leg.toMap(tripId)
              ..[DatabaseConstants.tripSegmentVehicleId] =
                  mappedVehicles[leg.vehicleId],
          );
        }
      }
      await batch.commit(noResult: true);
    }
    return summary == null ? _Outcome.imported : _Outcome.routeAdded;
  }

  Future<int> _importVehicle(Transaction txn, Vehicle? vehicle) async {
    // Raw query bindings support null for optional vehicle fields.
    final vehicles = await txn.rawQuery(
      '''
      SELECT ${DatabaseConstants.vehicleId} FROM ${DatabaseConstants.vehiclesTable}
      WHERE ${DatabaseConstants.vehicleName} = ?
        AND ${DatabaseConstants.vehicleRegistration} IS ?
        AND ${DatabaseConstants.vehicleMake} IS ?
        AND ${DatabaseConstants.vehicleModel} IS ?
      LIMIT 1
      ''',
      [
        vehicle?.name ?? _vehicleName,
        vehicle?.registration,
        vehicle?.make,
        vehicle?.model,
      ],
    );
    if (vehicles.isNotEmpty) {
      return vehicles.first[DatabaseConstants.vehicleId] as int;
    }
    final values =
        (vehicle ?? const Vehicle(name: _vehicleName))
            .copyWith(isDefault: false)
            .toMap()
          ..remove(DatabaseConstants.vehicleId);
    return txn.insert(DatabaseConstants.vehiclesTable, values);
  }

  Future<({int id, bool hasRoute})?> _findBackupMatch(
    Transaction txn,
    Trip trip,
  ) async {
    final rows = await txn.rawQuery(
      '''
      SELECT t.${DatabaseConstants.tripId},
        EXISTS(SELECT 1 FROM ${DatabaseConstants.locationPointsTable} p
          WHERE p.${DatabaseConstants.pointTripId} = t.${DatabaseConstants.tripId}) AS hasRoute
      FROM ${DatabaseConstants.tripsTable} t
      WHERE t.${DatabaseConstants.tripName} = ?
        AND t.${DatabaseConstants.tripStartTime} IS ?
        AND t.${DatabaseConstants.tripEndTime} = ?
      ORDER BY hasRoute DESC
      LIMIT 1
      ''',
      [
        trip.name,
        trip.startTime?.millisecondsSinceEpoch,
        trip.endTime!.millisecondsSinceEpoch,
      ],
    );
    if (rows.isEmpty) return null;
    return (
      id: rows.single[DatabaseConstants.tripId] as int,
      hasRoute: rows.single['hasRoute'] == 1,
    );
  }

  /// Compare the accepted route, since only those points appear in both a
  /// bulk export and a single-trip export. Ignore source database IDs.
  Future<bool> _hasRoute(Transaction txn, TripImportEntry entry) async {
    final accepted = entry.points.onRoute;
    final route = accepted.isEmpty ? entry.points : accepted;
    final first = route.first;
    final last = route.last;
    final rows = await txn.rawQuery(
      '''
      SELECT t.${DatabaseConstants.tripId}
      FROM ${DatabaseConstants.locationPointsTable} first
      JOIN ${DatabaseConstants.tripsTable} t
        ON t.${DatabaseConstants.tripId} = first.${DatabaseConstants.pointTripId}
      JOIN ${DatabaseConstants.locationPointsTable} last
        ON last.${DatabaseConstants.pointTripId} = first.${DatabaseConstants.pointTripId}
      WHERE t.${DatabaseConstants.tripEndTime} IS NOT NULL
        AND first.${DatabaseConstants.pointTimestamp} = ?
        AND first.${DatabaseConstants.pointLatitude} = ?
        AND first.${DatabaseConstants.pointLongitude} = ?
        AND last.${DatabaseConstants.pointTimestamp} = ?
        AND last.${DatabaseConstants.pointLatitude} = ?
        AND last.${DatabaseConstants.pointLongitude} = ?
        AND (t.${DatabaseConstants.tripPointCount} = ?
             OR t.${DatabaseConstants.tripPointCount} IS NULL)
      LIMIT 1
    ''',
      [
        first.timestamp.millisecondsSinceEpoch,
        first.latitude,
        first.longitude,
        last.timestamp.millisecondsSinceEpoch,
        last.latitude,
        last.longitude,
        entry.trip.pointCount,
      ],
    );
    return rows.isNotEmpty;
  }

  Future<bool> _hasSummary(Transaction txn, Trip trip) async {
    final start = trip.startTime!.millisecondsSinceEpoch;
    final end = trip.endTime!.millisecondsSinceEpoch;
    final rows = await txn.query(
      DatabaseConstants.tripsTable,
      columns: [DatabaseConstants.tripId],
      where:
          '''
        (${DatabaseConstants.tripName} = ? OR
          (${DatabaseConstants.tripName} = '' AND 'Trip ' || ${DatabaseConstants.tripId} = ?))
        AND ${DatabaseConstants.tripStartTime} >= ?
        AND ${DatabaseConstants.tripEndTime} <= ?
        AND ((${DatabaseConstants.tripStartTime} = ? AND ${DatabaseConstants.tripEndTime} = ?)
             OR (${DatabaseConstants.tripEndLatitude} IS NOT NULL AND ${DatabaseConstants.tripPointCount} = ?))
      ''',
      whereArgs: [
        trip.name,
        trip.name,
        start,
        end,
        start,
        end,
        trip.pointCount,
      ],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<int?> _findSummaryForRoute(Transaction txn, Trip trip) async {
    final rows = await txn.query(
      DatabaseConstants.tripsTable,
      columns: [DatabaseConstants.tripId],
      where:
          '''
        ${DatabaseConstants.tripName} = ?
        AND ${DatabaseConstants.tripStartTime} <= ?
        AND ${DatabaseConstants.tripEndTime} >= ?
        AND ${DatabaseConstants.tripEndLatitude} IS NULL
        AND ${DatabaseConstants.tripEndLongitude} IS NULL
        AND ${DatabaseConstants.tripPointCount} = ?
      ''',
      whereArgs: [
        trip.name,
        trip.startTime!.millisecondsSinceEpoch,
        trip.endTime!.millisecondsSinceEpoch,
        trip.pointCount,
      ],
      limit: 2,
    );
    return rows.length == 1
        ? rows.single[DatabaseConstants.tripId] as int
        : null;
  }
}

enum _Outcome { imported, routeAdded, duplicate }
