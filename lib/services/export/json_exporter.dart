import 'dart:convert';

import '../../models/location_point.dart';
import '../../models/recorded_stop.dart';
import '../../models/trip.dart';
import '../../models/trip_leg.dart';
import '../../models/vehicle.dart';
import 'trip_exporter.dart';

class JsonExporter implements TripExporter {
  @override
  Future<String> export({
    required String tripName,
    required List<LocationPoint> points,
    Trip? trip,
    Vehicle? vehicle,
    List<RecordedStop>? stops,
    List<TripLeg> legs = const [],
    Iterable<Vehicle> legVehicles = const [],
  }) async {
    final json = {
      "tripName": tripName,
      "pointCount": points.length,
      "exportedAt": DateTime.now().toIso8601String(),
      "points": points.map((point) => point.toMap()).toList(),
      if (trip != null) "trip": trip.toMap(),
      if (vehicle != null) "vehicle": vehicle.toMap(),
      if (stops != null) "stops": stops.map((stop) => stop.toMap()).toList(),
      if (legs.isNotEmpty && trip?.id != null)
        "legs": [for (final leg in legs) leg.toMap(trip!.id!)],
      if (legVehicles.isNotEmpty)
        "legVehicles": [for (final car in legVehicles) car.toMap()],
    };

    return const JsonEncoder.withIndent("  ").convert(json);
  }
}
