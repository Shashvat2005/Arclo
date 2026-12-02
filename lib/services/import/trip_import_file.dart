import 'dart:convert';

import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/recorded_stop.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/trip_leg.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/services/export/trip_csv_columns.dart';
import 'package:car_tracker/services/trip/trip_statistics_service.dart';
import 'package:csv/csv.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as path;
import 'package:xml/xml.dart';

typedef TripImportEntry = ({
  Trip trip,
  List<LocationPoint> points,
  ({
    Vehicle? vehicle,
    List<RecordedStop> stops,
    List<TripLeg> legs,
    Map<int, Vehicle> legVehicles,
  })?
  backup,
});

List<TripImportEntry> parseTripImportFile(String name, String contents) {
  final fallback = path.basenameWithoutExtension(name);
  final entries = switch (path.extension(name).toLowerCase()) {
    '.csv' => _parseCsv(contents),
    '.json' => [_parseJson(contents, fallback)],
    '.gpx' => _parseGpx(contents, fallback),
    _ => throw const FormatException('Choose a GPX, JSON, or CSV export.'),
  };
  if (entries.isEmpty) throw const FormatException('No trips found.');
  return entries;
}

TripImportEntry _parseJson(String contents, String fallback) {
  final Object? data;
  try {
    data = jsonDecode(contents);
  } on FormatException {
    throw const FormatException('Invalid JSON.');
  }
  if (data is! Map<String, dynamic> || data['points'] is! List) {
    throw const FormatException('This JSON file has no trip points.');
  }

  final points = <LocationPoint>[];
  for (final point in data['points'] as List) {
    if (point is! Map<String, dynamic>) {
      throw const FormatException('Invalid JSON route point.');
    }
    points.add(
      LocationPoint(
        latitude: _number(point['latitude'], min: -90, max: 90),
        longitude: _number(point['longitude'], min: -180, max: 180),
        altitude: _number(point['altitude'] ?? 0),
        speed: _number(point['speed'] ?? 0),
        bearing: _number(point['bearing'] ?? 0),
        accuracy: _number(point['accuracy'] ?? 0),
        verticalAccuracy: _optionalNumber(point['verticalAccuracy']),
        speedAccuracy: _optionalNumber(point['speedAccuracy']),
        timestamp: _time(point['timestamp']),
        isFiltered: point['isFiltered'] == 1 ? 1 : 0,
      ),
    );
  }
  if (data.containsKey('trip')) {
    try {
      final trip = Trip.fromMap(data['trip'] as Map<String, dynamic>);
      if (trip.endTime == null) {
        throw const FormatException('The backup trip is unfinished.');
      }
      final vehicle = data['vehicle'] as Map<String, dynamic>?;
      final stops = data['stops'] as List? ?? const [];
      final legs = [
        for (final leg in data['legs'] as List? ?? const [])
          TripLeg.fromMap(leg as Map<String, dynamic>),
      ];
      final cars = [
        for (final car in data['legVehicles'] as List? ?? const [])
          Vehicle.fromMap(car as Map<String, dynamic>),
      ];
      final legVehicles = {
        for (final car in cars)
          if (car.id != null) car.id!: car,
      };
      var expectedStart = trip.startTime ?? trip.createdAt;
      for (final leg in legs) {
        final end = leg.end;
        if (!leg.start.isAtSameMomentAs(expectedStart) ||
            end == null ||
            !end.isAfter(leg.start) ||
            (leg.mode == TravelMode.car
                ? !legVehicles.containsKey(leg.vehicleId)
                : leg.vehicleId != null)) {
          throw const FormatException('Invalid trip legs.');
        }
        expectedStart = end;
      }
      if (legs.isNotEmpty && !expectedStart.isAtSameMomentAs(trip.endTime!)) {
        throw const FormatException('Trip legs must cover the whole trip.');
      }
      return (
        trip: trip,
        points: points,
        backup: (
          vehicle: vehicle == null ? null : Vehicle.fromMap(vehicle),
          legs: legs,
          legVehicles: legVehicles,
          stops: [
            for (final stop in stops)
              RecordedStop.fromMap(stop as Map<String, dynamic>),
          ],
        ),
      );
    } on TypeError {
      throw const FormatException('Invalid trip backup.');
    }
  }
  return _fromRoute(_name(data['tripName'], fallback), points);
}

List<TripImportEntry> _parseGpx(String contents, String fallback) {
  final XmlElement root;
  try {
    root = _readGpxDocument(contents).rootElement;
  } on XmlException {
    throw const FormatException('Invalid GPX.');
  }
  if (root.localName != 'gpx') {
    throw const FormatException('This file is not a GPX track.');
  }

  final metadata = root.findElements('metadata', namespace: '*').firstOrNull;
  final documentName = _name(_text(metadata, 'name'), fallback);
  final entries = <TripImportEntry>[];
  for (final track in root.findElements('trk', namespace: '*')) {
    final points = <LocationPoint>[];
    for (final segment in track.findElements('trkseg', namespace: '*')) {
      LocationPoint? previous;
      for (final point in segment.findElements('trkpt', namespace: '*')) {
        final latitude = _number(point.getAttribute('lat'), min: -90, max: 90);
        final longitude = _number(
          point.getAttribute('lon'),
          min: -180,
          max: 180,
        );
        final timestamp = _time(_text(point, 'time'));
        final elapsed = previous == null
            ? 0.0
            : timestamp.difference(previous.timestamp).inMilliseconds / 1000;
        final here = LatLng(latitude, longitude);
        const distance = Distance(roundResult: false, calculator: Haversine());
        final fix = LocationPoint(
          latitude: latitude,
          longitude: longitude,
          altitude: _number(_text(point, 'ele') ?? 0),
          speed: previous != null && elapsed > 0
              ? distance(previous.latLng, here) / elapsed
              : 0,
          bearing: previous == null
              ? 0
              : distance.bearing(previous.latLng, here),
          accuracy: 0,
          timestamp: timestamp,
        );
        points.add(fix);
        previous = fix;
      }
    }
    if (points.isNotEmpty) {
      entries.add(
        _fromRoute(_name(_text(track, 'name'), documentName), points),
      );
    }
  }
  if (entries.isEmpty) throw const FormatException('No track points found.');
  return entries;
}

XmlDocument _readGpxDocument(String contents) {
  try {
    return XmlDocument.parse(contents);
  } on XmlException {
    // Early app exports interpolated the trip name into XML without escaping.
    final ownExport = RegExp(r'<gpx\b[^>]*\bcreator="(?:Arclo|Car Tracker)"');
    if (!ownExport.hasMatch(contents)) rethrow;
    const entities = XmlDefaultEntityMapping.xml();
    return XmlDocument.parse(
      contents.replaceAllMapped(
        RegExp(r'<name>(.*?)</name>', dotAll: true),
        (name) => '<name>${entities.encodeText(name[1]!)}</name>',
      ),
    );
  }
}

String? _text(XmlElement? parent, String name) =>
    parent?.findElements(name, namespace: '*').firstOrNull?.innerText;

TripImportEntry _fromRoute(String name, List<LocationPoint> points) {
  if (points.isEmpty) throw const FormatException('No route points found.');
  points.sort((a, b) => a.timestamp.compareTo(b.timestamp));
  final accepted = points.onRoute;
  final track = accepted.isEmpty ? points : accepted;
  final first = track.first;
  final last = track.last;
  final stats = TripStatisticsService().calculate(accepted);
  return (
    trip: Trip(
      name: name,
      vehicleId: 0, // Assigned in the import transaction.
      createdAt: first.timestamp,
      startTime: first.timestamp,
      endTime: last.timestamp,
      startLatitude: first.latitude,
      startLongitude: first.longitude,
      endLatitude: last.latitude,
      endLongitude: last.longitude,
      totalDistance: stats.totalDistance,
      totalDuration: stats.totalDuration,
      movingDuration: stats.movingDuration,
      stopDuration: stats.stopDuration,
      averageSpeed: stats.averageSpeed,
      movingAverageSpeed: stats.movingAverageSpeed,
      maxSpeed: stats.maxSpeed,
      maxElevation: stats.maxElevation,
      minElevation: stats.minElevation,
      pointCount: stats.pointCount,
    ),
    points: points,
    backup: null,
  );
}

List<TripImportEntry> _parseCsv(String contents) {
  final rows = Csv(fieldDelimiter: ',').decode(contents);
  final header = rows.firstOrNull ?? const [];
  final columns = {
    for (final field in TripCsvColumn.values)
      field: header.indexWhere(
        (cell) => cell.toString().trim() == field.header,
      ),
  };
  if (columns.values.any((index) => index == -1)) {
    throw const FormatException('Choose a CSV from Export Data.');
  }

  final entries = <TripImportEntry>[];
  for (final row in rows.skip(1)) {
    if (row.every((cell) => cell.toString().trim().isEmpty)) continue;
    if (row.length != header.length) {
      throw const FormatException('A CSV row has the wrong number of columns.');
    }
    String field(TripCsvColumn column) => row[columns[column]!].toString();
    double value(TripCsvColumn column, {double scale = 1, double? min = 0}) =>
        _number(_number(field(column), min: min) * scale);

    final duration = value(TripCsvColumn.duration, scale: 60);
    final startValue = field(TripCsvColumn.start).trim();
    final endValue = field(TripCsvColumn.end).trim();
    if (startValue.isEmpty && endValue.isEmpty) {
      throw const FormatException('A CSV trip has no start or end time.');
    }
    final durationMillis = _number(duration * 1000).round();
    final savedEnd = endValue.isEmpty ? null : _time(endValue);
    final start = startValue.isEmpty
        ? _time(savedEnd!.millisecondsSinceEpoch - durationMillis)
        : _time(startValue);
    final end =
        savedEnd ?? _time(start.millisecondsSinceEpoch + durationMillis);
    if (end.isBefore(start)) {
      throw const FormatException('A CSV trip ends before it starts.');
    }
    final moving = value(TripCsvColumn.moving, scale: 60);
    final distance = value(TripCsvColumn.distance, scale: 1000);
    final name = _name(
      field(TripCsvColumn.name),
      'Trip ${field(TripCsvColumn.id)}',
    );

    entries.add((
      trip: Trip(
        id: int.tryParse(field(TripCsvColumn.id)),
        name: name,
        vehicleId: 0, // Assigned in the import transaction.
        createdAt: start,
        startTime: start,
        endTime: end,
        // The schema requires starting coordinates. With no route or end
        // coordinates this remains a summary and draws no map markers.
        startLatitude: 0,
        startLongitude: 0,
        totalDistance: distance,
        totalDuration: duration,
        movingDuration: moving,
        stopDuration: value(TripCsvColumn.stopped, scale: 60),
        averageSpeed: value(TripCsvColumn.averageSpeed, scale: 1 / 3.6),
        movingAverageSpeed: moving > 0 ? distance / moving : 0,
        maxSpeed: value(TripCsvColumn.maxSpeed, scale: 1 / 3.6),
        maxElevation: value(TripCsvColumn.maxElevation, min: null),
        minElevation: value(TripCsvColumn.minElevation, min: null),
        pointCount: value(TripCsvColumn.pointCount).round(),
      ),
      points: const [],
      backup: null,
    ));
  }
  return entries;
}

String _name(Object? input, String fallback) {
  final name = input is String ? input.trim() : '';
  return name.isEmpty ? fallback : name;
}

double? _optionalNumber(Object? input) => input == null ? null : _number(input);

double _number(Object? input, {double? min, double? max}) {
  final value = input is num ? input.toDouble() : double.tryParse('$input');
  if (value == null ||
      !value.isFinite ||
      (min != null && value < min) ||
      (max != null && value > max)) {
    throw const FormatException('A trip contains an invalid number.');
  }
  return value;
}

DateTime _time(Object? input) {
  if (input is int && input.abs() <= 8640000000000000) {
    return DateTime.fromMillisecondsSinceEpoch(input, isUtc: true);
  }
  final time = input is String ? DateTime.tryParse(input.trim()) : null;
  if (time != null) return time;
  throw const FormatException(
    'A trip contains a missing or invalid timestamp.',
  );
}
