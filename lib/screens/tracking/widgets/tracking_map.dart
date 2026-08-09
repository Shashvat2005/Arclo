import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class TrackingMap extends StatelessWidget {
  const TrackingMap({
    super.key,
    required this.mapController,
    required this.rawPolyline,
    required this.filteredPolyline,
    this.currentPoint,
    this.initialCenter = const LatLng(25.2048, 55.2708),
    this.initialZoom = 14,
  });

  final MapController mapController;
  final List<LatLng> rawPolyline;
  final List<LatLng> filteredPolyline;
  final LatLng? currentPoint;
  final LatLng initialCenter;
  final double initialZoom;

  @override
  Widget build(BuildContext context) {
    return FlutterMap(
      mapController: mapController,
      options: MapOptions(
        initialCenter: initialCenter,
        initialZoom: initialZoom,
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.example.car_tracker',
        ),
        PolylineLayer(
          polylines: [
            if (rawPolyline.length >= 2)
              Polyline(points: rawPolyline, strokeWidth: 3, color: Colors.red),
            if (filteredPolyline.length >= 2)
              Polyline(
                points: filteredPolyline,
                strokeWidth: 5,
                color: Colors.blue,
              ),
          ],
        ),
        if (currentPoint != null)
          MarkerLayer(
            markers: [
              Marker(
                point: currentPoint!,
                width: 20,
                height: 20,
                child: const Icon(
                  Icons.location_pin,
                  color: Colors.blue,
                  size: 35,
                ),
              ),
            ],
          ),
      ],
    );
  }
}
