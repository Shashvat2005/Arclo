import '../../models/location_point.dart';

/// Base interface for all trip exporters.
///
/// Implementations convert a list of LocationPoints into a
/// specific file format (JSON, GPX, KML, CSV, etc.).
///
/// Exporters DO NOT save files.
/// They only generate the file contents.
abstract class TripExporter {
  Future<String> export({
    required String tripName,
    required List<LocationPoint> points,
  });
}
