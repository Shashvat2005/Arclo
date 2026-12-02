import 'package:car_tracker/design/brand/arclo_brand.dart';

abstract final class TripExportFiles {
  static const singleTripDirectory = 'Trips';
  static const libraryBackupDirectory = 'Library Backups';
  static const bulkDirectoryPrefix = '${Arclo.fileCreator}_Export_';

  static bool isBulkDirectoryName(String name) =>
      name.startsWith(bulkDirectoryPrefix) ||
      name.startsWith('Car Tracker_Export_');

  static const summary = 'all_trips.csv';
  static const backup = 'trip-backup.json';
  static const legacyRoute = 'trip.json';
  static const gpx = 'trip.gpx';
}
