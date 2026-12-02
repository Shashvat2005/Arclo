import 'dart:io';

import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/services/export/trip_export_files.dart';
import 'package:car_tracker/services/offline_map_service.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

enum AppStorageCategory { database, offlineMaps, exports, mapCache }

class AppStorageService {
  const AppStorageService();

  /// Null means that a category could not be read. Absent directories, e.g.
  /// exports before the first export, use zero bytes.
  Future<Map<AppStorageCategory, int?>> measure() async => Map.fromEntries(
    await Future.wait([
      for (final category in AppStorageCategory.values)
        _measure(category).then((bytes) => MapEntry(category, bytes)),
    ]),
  );

  Future<int?> _measure(AppStorageCategory category) async {
    try {
      return await switch (category) {
        AppStorageCategory.database => _databaseBytes(),
        AppStorageCategory.offlineMaps => _offlineMapBytes(),
        AppStorageCategory.exports => _exportBytes(),
        AppStorageCategory.mapCache => _mapCacheBytes(),
      };
    } on FileSystemException {
      return null;
    } on MissingPlatformDirectoryException {
      return null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } on DatabaseException {
      return null;
    }
  }

  Future<int> _databaseBytes() async {
    final location = path.join(
      await getDatabasesPath(),
      DatabaseConstants.databaseName,
    );
    final sizes = await Future.wait([
      for (final suffix in ['', '-journal', '-wal', '-shm'])
        _fileBytes('$location$suffix'),
    ]);
    return sizes.fold<int>(0, (total, size) => total + size);
  }

  Future<int> _offlineMapBytes() async => _directoryBytes(
    Directory(
      path.join(
        (await getApplicationSupportDirectory()).path,
        OfflineMapService.storageFolder,
      ),
    ),
  );

  Future<int> _mapCacheBytes() async => _directoryBytes(
    // flutter_map's built-in NetworkTileProvider cache uses this subdirectory.
    Directory(
      path.join((await getApplicationCacheDirectory()).path, 'fm_cache'),
    ),
  );

  Future<int> _exportBytes() async {
    final documents = await getApplicationDocumentsDirectory();
    if (!await documents.exists()) return 0;
    var bytes = 0;
    await for (final entry in documents.list(followLinks: false)) {
      if (entry is! Directory) continue;
      final name = path.basename(entry.path);
      if (name == TripExportFiles.singleTripDirectory ||
          name == TripExportFiles.libraryBackupDirectory ||
          TripExportFiles.isBulkDirectoryName(name)) {
        bytes += await _directoryBytes(entry);
      }
    }
    return bytes;
  }

  Future<int> _directoryBytes(Directory directory) async {
    if (!await directory.exists()) return 0;
    var bytes = 0;
    try {
      await for (final entry in directory.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entry is File) bytes += await _fileBytes(entry.path);
      }
    } on FileSystemException {
      // The OS can evict a cache while it is being scanned.
      if (await directory.exists()) rethrow;
      return 0;
    }
    return bytes;
  }

  Future<int> _fileBytes(String location) async {
    final stat = await FileStat.stat(location);
    return stat.type == FileSystemEntityType.file ? stat.size : 0;
  }
}
