import 'package:car_tracker/core/orientation/map_orientation.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/utils/finite_value.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class HomeMap extends StatelessWidget {
  const HomeMap({
    super.key,
    required this.mapController,
    required this.rawSegments,
    required this.filteredSegments,
    required this.currentPoint,
    this.initialLocation,
    this.isTracking = false,
    this.accuracy = 0.0,
    this.markerBearing,
    this.onUserMovedMap,
  });

  final MapController mapController;
  /// The recorded route, already broken wherever the recording could not
  /// account for the interval — a tunnel, an outage, or an interruption the
  /// trip was resumed from. Each run is drawn on its own so no line is ever
  /// invented across ground the vehicle may not have covered.
  final List<List<LatLng>> rawSegments;
  final List<List<LatLng>> filteredSegments;
  final LocationPoint? currentPoint;
  final LocationPoint? initialLocation;
  final bool isTracking;
  final double accuracy;

  /// Direction of travel for the vehicle marker, in degrees. Null when there
  /// is no trustworthy course — at a standstill the marker holds still rather
  /// than spinning on GPS noise.
  final double? markerBearing;

  /// Fired when the user drags, pinches or rotates the map themselves, which
  /// is what ends follow mode. Programmatic camera moves do not fire it.
  final VoidCallback? onUserMovedMap;

  @override
  Widget build(BuildContext context) {
    final center =
        _safeLatLng(initialLocation) ?? const LatLng(25.2048, 55.2708);
    final markerPoint = _safeLatLng(currentPoint);
    final safeAccuracy = FiniteValue.doubleValue(accuracy, min: 0);

    // The marker turns with the map layer, so this is the true bearing and
    // carries no correction for the camera's own rotation.
    final safeBearing = MapOrientationController.normalizeDegrees(
      FiniteValue.doubleValue(markerBearing, min: 0),
    );

    return FlutterMap(
      mapController: mapController,
      options: MapOptions(
        initialCenter: center,
        initialZoom: 14,
        // hasGesture separates the user's own panning from the camera moves
        // this app makes while following, so following only ends when the
        // user actually takes hold of the map.
        onPositionChanged: (_, hasGesture) {
          if (hasGesture) onUserMovedMap?.call();
        },
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.example.car_tracker',
        ),
        PolylineLayer(
          polylines: [
            for (final segment in rawSegments)
              if (segment.length >= 2)
                Polyline(points: segment, strokeWidth: 5, color: Colors.red),
            for (final segment in filteredSegments)
              if (segment.length >= 2)
                Polyline(
                  points: segment,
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
                  angle: MapOrientationController.toRadians(safeBearing),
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
