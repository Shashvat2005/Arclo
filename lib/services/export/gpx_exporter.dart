import 'package:car_tracker/core/location/route_segments.dart';
import 'package:car_tracker/design/brand/arclo_brand.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:xml/xml.dart';

import 'trip_exporter.dart';

class GPXExporter implements TripExporter {
  @override
  Future<String> export({
    required String tripName,
    required List<LocationPoint> points,
  }) async {
    final buffer = StringBuffer();
    final name = const XmlDefaultEntityMapping.xml().encodeText(tripName);

    buffer.writeln('<?xml version="1.0" encoding="UTF-8"?>');

    buffer.writeln(
      '<gpx version="1.1" creator="${Arclo.fileCreator}" '
      'xmlns="http://www.topografix.com/GPX/1/1">',
    );

    buffer.writeln('<metadata>');
    buffer.writeln('<name>$name</name>');
    buffer.writeln('<time>${DateTime.now().toUtc().toIso8601String()}</time>');
    buffer.writeln('</metadata>');

    buffer.writeln('<trk>');
    buffer.writeln('<name>$name</name>');
    buffer.writeln('<trkseg>');

    LocationPoint? previous;
    for (final point in points) {
      if (previous != null && RouteGap.isGap(previous, point)) {
        buffer.writeln('</trkseg>');
        buffer.writeln('<trkseg>');
      }
      previous = point;
      buffer.writeln(
        '<trkpt lat="${point.latitude}" lon="${point.longitude}">',
      );

      buffer.writeln('<ele>${point.altitude}</ele>');

      buffer.writeln(
        '<time>${point.timestamp.toUtc().toIso8601String()}</time>',
      );

      buffer.writeln('</trkpt>');
    }

    buffer.writeln('</trkseg>');
    buffer.writeln('</trk>');
    buffer.writeln('</gpx>');

    return buffer.toString();
  }
}
