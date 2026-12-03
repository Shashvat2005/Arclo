import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../../models/location_point.dart';
import 'gpx_exporter.dart';
import 'json_exporter.dart';
import 'trip_export_files.dart';

/// A file format a single trip can be written as.
enum TripExportFormat {
  gpx('GPX', 'gpx'),
  json('JSON', 'json');

  const TripExportFormat(this.label, this.extension);

  /// Shown in the format selector.
  final String label;
  final String extension;
}

class ExportService {
  ExportService._();

  static final ExportService instance = ExportService._();

  final JsonExporter _jsonExporter = JsonExporter();
  final GPXExporter _gpxExporter = GPXExporter();

  /// Writes a trip in the requested [formats] and returns the files written.
  ///
  /// Same directory layout and exporters as [exportTrip]; this variant just
  /// lets the caller pick which formats to produce. Files are named after the
  /// trip so they are recognisable once shared or saved to Files.
  Future<List<File>> exportTripFiles({
    required String tripName,
    required List<LocationPoint> points,
    required Set<TripExportFormat> formats,
    String? backupJson,
  }) async {
    if (formats.isEmpty) return const [];

    final tripDirectory = await _tripDirectory(tripName);
    final safeName = _sanitizeFileName(tripName);

    final written = <File>[];

    for (final format in TripExportFormat.values) {
      if (!formats.contains(format)) continue;

      final content = switch (format) {
        TripExportFormat.gpx => await _gpxExporter.export(
          tripName: tripName,
          points: points,
        ),
        TripExportFormat.json =>
          backupJson ??
              await _jsonExporter.export(tripName: tripName, points: points),
      };

      final file = File(
        path.join(tripDirectory.path, '$safeName.${format.extension}'),
      );
      await file.writeAsString(content);
      written.add(file);
    }

    return written;
  }

  /// Creates (if needed) and returns Documents/Trips/`tripName`.
  Future<Directory> _tripDirectory(String tripName) async {
    final documentsDirectory = await getApplicationDocumentsDirectory();

    final tripsDirectory = Directory(
      path.join(documentsDirectory.path, TripExportFiles.singleTripDirectory),
    );
    if (!await tripsDirectory.exists()) {
      await tripsDirectory.create(recursive: true);
    }

    final tripDirectory = Directory(
      path.join(tripsDirectory.path, _sanitizeFileName(tripName)),
    );
    if (!await tripDirectory.exists()) {
      await tripDirectory.create(recursive: true);
    }

    return tripDirectory;
  }

  /// Exports a trip as both JSON and GPX.
  ///
  /// Folder structure:
  ///
  /// Documents/
  /// └── Trips/
  ///     └── `Trip Name`/
  ///         ├── trip.json
  ///         └── trip.gpx
  Future<ExportResult> exportTrip({
    required String tripName,
    required List<LocationPoint> points,
    String? backupJson,
  }) async {
    // -------------------------------------------------------------------------
    // App Documents Directory
    // -------------------------------------------------------------------------

    final documentsDirectory = await getApplicationDocumentsDirectory();

    // -------------------------------------------------------------------------
    // Trips Directory
    // -------------------------------------------------------------------------

    final tripsDirectory = Directory(
      path.join(documentsDirectory.path, TripExportFiles.singleTripDirectory),
    );

    if (!await tripsDirectory.exists()) {
      await tripsDirectory.create(recursive: true);
    }

    // -------------------------------------------------------------------------
    // Trip Directory
    // -------------------------------------------------------------------------

    final safeTripName = _sanitizeFileName(tripName);

    final tripDirectory = Directory(
      path.join(tripsDirectory.path, safeTripName),
    );

    if (!await tripDirectory.exists()) {
      await tripDirectory.create(recursive: true);
    }

    // -------------------------------------------------------------------------
    // Generate File Contents
    // -------------------------------------------------------------------------

    final jsonContent =
        backupJson ??
        await _jsonExporter.export(tripName: tripName, points: points);

    final gpxContent = await _gpxExporter.export(
      tripName: tripName,
      points: points,
    );

    // -------------------------------------------------------------------------
    // File Paths
    // -------------------------------------------------------------------------

    final jsonFile = File(path.join(tripDirectory.path, 'trip.json'));

    final gpxFile = File(path.join(tripDirectory.path, 'trip.gpx'));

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
    final name = input.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_').trim();
    return name.isEmpty || name == '.' || name == '..' ? 'Trip' : name;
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
