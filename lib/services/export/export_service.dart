import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../../models/location_point.dart';
import 'gpx_exporter.dart';
import 'json_exporter.dart';

class ExportService {
  ExportService._();

  static final ExportService instance = ExportService._();

  final JsonExporter _jsonExporter = JsonExporter();
  final GPXExporter _gpxExporter = GPXExporter();

  /// Exports a trip as both JSON and GPX.
  ///
  /// Folder structure:
  ///
  /// Documents/
  /// └── Trips/
  ///     └── <Trip Name>/
  ///         ├── trip.json
  ///         └── trip.gpx
  Future<ExportResult> exportTrip({
    required String tripName,
    required List<LocationPoint> points,
  }) async {
    // -------------------------------------------------------------------------
    // App Documents Directory
    // -------------------------------------------------------------------------

    final documentsDirectory = await getApplicationDocumentsDirectory();

    // -------------------------------------------------------------------------
    // Trips Directory
    // -------------------------------------------------------------------------

    final tripsDirectory = Directory(
      path.join(
        documentsDirectory.path,
        'Trips',
      ),
    );

    if (!await tripsDirectory.exists()) {
      await tripsDirectory.create(recursive: true);
    }

    // -------------------------------------------------------------------------
    // Trip Directory
    // -------------------------------------------------------------------------

    final safeTripName = _sanitizeFileName(tripName);

    final tripDirectory = Directory(
      path.join(
        tripsDirectory.path,
        safeTripName,
      ),
    );

    if (!await tripDirectory.exists()) {
      await tripDirectory.create(recursive: true);
    }

    // -------------------------------------------------------------------------
    // Generate File Contents
    // -------------------------------------------------------------------------

    final jsonContent = await _jsonExporter.export(
      tripName: tripName,
      points: points,
    );

    final gpxContent = await _gpxExporter.export(
      tripName: tripName,
      points: points,
    );

    // -------------------------------------------------------------------------
    // File Paths
    // -------------------------------------------------------------------------

    final jsonFile = File(
      path.join(
        tripDirectory.path,
        'trip.json',
      ),
    );

    final gpxFile = File(
      path.join(
        tripDirectory.path,
        'trip.gpx',
      ),
    );

    // -------------------------------------------------------------------------
    // Write Files
    // -------------------------------------------------------------------------

    await jsonFile.writeAsString(jsonContent);

    await gpxFile.writeAsString(gpxContent);

    return ExportResult(
      tripDirectory: tripDirectory.path,
      jsonPath: jsonFile.path,
      gpxPath: gpxFile.path,
    );
  }

  /// Removes invalid filename characters.
  String _sanitizeFileName(String input) {
    return input.replaceAll(
      RegExp(r'[<>:"/\\|?*]'),
      '_',
    );
  }
}

/// Result returned after exporting.
class ExportResult {
  final String tripDirectory;

  final String jsonPath;

  final String gpxPath;

  const ExportResult({
    required this.tripDirectory,
    required this.jsonPath,
    required this.gpxPath,
  });
}