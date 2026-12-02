import 'dart:io';

import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/services/app_storage_service.dart';
import 'package:car_tracker/services/export/trip_export_files.dart';
import 'package:car_tracker/services/offline_map_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import 'support/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'measures only the app files belonging to each storage category',
    () async {
      await useIsolatedDatabase('app_storage');
      final root = await Directory.systemTemp.createTemp('arclo-storage-');
      addTearDown(() => root.delete(recursive: true));
      final database = await getDatabasesPath();
      addTearDown(() => Directory(database).delete(recursive: true));
      final locations = {
        'getApplicationDocumentsDirectory': path.join(root.path, 'documents'),
        'getApplicationSupportDirectory': path.join(root.path, 'support'),
        'getApplicationCacheDirectory': path.join(root.path, 'cache'),
      };
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => locations[call.method],
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      const service = AppStorageService();
      expect(await service.measure(), {
        for (final category in AppStorageCategory.values) category: 0,
      });

      Future<void> write(String location, int bytes) async {
        final file = File(location);
        await file.parent.create(recursive: true);
        await file.writeAsBytes(List.filled(bytes, 0));
      }

      final docs = locations['getApplicationDocumentsDirectory']!;
      final support = locations['getApplicationSupportDirectory']!;
      final cache = locations['getApplicationCacheDirectory']!;
      final dbFile = path.join(database, DatabaseConstants.databaseName);
      await write(dbFile, 100);
      await write('$dbFile-wal', 10);
      await write(path.join(database, 'unrelated.db'), 50);
      await write(
        path.join(support, OfflineMapService.storageFolder, 'local.pmtiles'),
        200,
      );
      await write(
        path.join(
          docs,
          TripExportFiles.singleTripDirectory,
          'walk',
          'walk.gpx',
        ),
        25,
      );
      await write(
        path.join(
          docs,
          '${TripExportFiles.bulkDirectoryPrefix}today',
          'Trip_1',
          TripExportFiles.backup,
        ),
        20,
      );
      await write(
        path.join(docs, 'Car Tracker_Export_old', TripExportFiles.summary),
        7,
      );
      await write(path.join(docs, 'other', 'user-file.json'), 70);
      await write(path.join(cache, 'fm_cache', 'tile'), 30);
      await write(path.join(cache, 'file_picker', 'temporary-file'), 60);

      final usage = {
        AppStorageCategory.database: 110,
        AppStorageCategory.offlineMaps: 200,
        AppStorageCategory.exports: 52,
        AppStorageCategory.mapCache: 30,
      };
      expect(await service.measure(), usage);

      locations.remove('getApplicationCacheDirectory');
      expect(await service.measure(), {
        ...usage,
        AppStorageCategory.mapCache: null,
      });
    },
  );
}
