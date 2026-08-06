import 'package:car_tracker/models/location_point.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class HomeMap extends StatelessWidget {
  const HomeMap({
    super.key,
    required this.mapController,
    required this.rawPolyline,
    required this.filteredPolyline,
    required this.currentPoint,
    this.initialLocation,
  });

  final MapController mapController;
  final List<LatLng> rawPolyline;
  final List<LatLng> filteredPolyline;
  final LocationPoint? currentPoint;
  final LocationPoint? initialLocation;

  @override
  Widget build(BuildContext context) {
    final center = initialLocation?.latLng ?? const LatLng(25.2048, 55.2708);

    return FlutterMap(
      mapController: mapController,
      options: MapOptions(initialCenter: center, initialZoom: 14),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.example.car_tracker',
        ),
        PolylineLayer(
          polylines: [
            if (rawPolyline.length >= 2)
              Polyline(points: rawPolyline, strokeWidth: 5, color: Colors.red),
            if (filteredPolyline.length >= 2)
              Polyline(
                points: filteredPolyline,
                strokeWidth: 3,
                color: Colors.blue,
              ),
          ],
        ),
        if (currentPoint != null)
          MarkerLayer(
            markers: [
              Marker(
                point: currentPoint!.latLng,
                width: 38,
                height: 38,
                child: const Icon(
                  Icons.location_pin,
                  color: Colors.blue,
                  size: 38,
                ),
              ),
            ],
          ),
      ],
    );
  }
}
