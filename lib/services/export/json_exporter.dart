import 'dart:convert';

import '../../models/location_point.dart';
import 'trip_exporter.dart';

class JsonExporter implements TripExporter {
  @override
  Future<String> export({
    required String tripName,
    required List<LocationPoint> points,
  }) async {
    final json = {
      "tripName": tripName,
      "pointCount": points.length,
      "exportedAt": DateTime.now().toIso8601String(),
      "points": points.map((point) => point.toMap()).toList(),
    };

    return const JsonEncoder.withIndent("  ").convert(json);
  }
}
