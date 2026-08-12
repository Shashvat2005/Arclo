import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/utils/finite_value.dart';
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
    this.isTracking = false,
    this.accuracy = 0.0,
  });

  final MapController mapController;
  final List<LatLng> rawPolyline;
  final List<LatLng> filteredPolyline;
  final LocationPoint? currentPoint;
  final LocationPoint? initialLocation;
  final bool isTracking;
  final double accuracy;

  @override
  Widget build(BuildContext context) {
    final center =
        _safeLatLng(initialLocation) ?? const LatLng(25.2048, 55.2708);
    final markerPoint = _safeLatLng(currentPoint);
    final safeAccuracy = FiniteValue.doubleValue(accuracy, min: 0);
    final safeBearing = FiniteValue.doubleValue(currentPoint?.bearing, min: 0);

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
        // Accuracy circle (only when not tracking)
        if (markerPoint != null && !isTracking && safeAccuracy > 0)
          CircleLayer(
            circles: [
              CircleMarker(
                point: markerPoint,
                radius: safeAccuracy,
                color: const Color(0xFF2563EB).withValues(alpha: 0.15),
                borderColor: const Color(0xFF2563EB).withValues(alpha: 0.5),
                borderStrokeWidth: 2,
              ),
            ],
          ),
        if (markerPoint != null)
          MarkerLayer(
            markers: [
              Marker(
                point: markerPoint,
                width: 48,
                height: 48,
                child: Transform.rotate(
                  angle: safeBearing * 3.141592653589793 / 180,
                  child: const Icon(
                    Icons.navigation_rounded,
                    color: Color(0xFF2563EB),
                    size: 32,
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }

  LatLng? _safeLatLng(LocationPoint? point) {
    if (point == null ||
        !FiniteValue.isFiniteNumber(point.latitude) ||
        !FiniteValue.isFiniteNumber(point.longitude)) {
      return null;
    }

    return LatLng(point.latitude, point.longitude);
  }
}
