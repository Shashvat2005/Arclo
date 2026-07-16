import 'dart:async';

import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/services/export/export_service.dart';
import 'package:car_tracker/services/location_service.dart';
import 'package:car_tracker/services/permission_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class TrackingScreen extends StatefulWidget {
  const TrackingScreen({super.key});

  @override
  State<TrackingScreen> createState() => _TrackingScreenState();
}

class _TrackingScreenState extends State<TrackingScreen> {
  final LocationService _locationService = LocationService();
  final PermissionService _permissionService = PermissionService();
  final LocationFilter _locationFilter = LocationFilter();

  final MapController _mapController = MapController();

  StreamSubscription<LocationPoint>? _subscription;

  final List<LocationPoint> _rawPoints = [];
  final List<LocationPoint> _filteredPoints = [];

  final List<String> _logs = [];

  LocationPoint? _currentPoint;

  bool _tracking = false;

  //---------------------------------------------------------------------------
  // Lifecycle
  //---------------------------------------------------------------------------

  @override
  void dispose() {
    _subscription?.cancel();
    _locationService.dispose();
    super.dispose();
  }

  void _log(String message) {
    setState(() {
      _logs.insert(
        0,
        "${DateTime.now().toString().substring(11, 19)}  $message",
      );

      if (_logs.length > 10) {
        _logs.removeLast();
      }
    });
  }

  //---------------------------------------------------------------------------
  // Tracking
  //---------------------------------------------------------------------------

  Future<void> _startTracking() async {
    if (_tracking) return;

    final granted = await _permissionService.prepareForTracking();

    if (!granted) {
      return;
    }

    await _locationService.startTracking();

    _tracking = true;

    _subscription = _locationService.stream.listen((point) {
      final result = _locationFilter.process(point);

      setState(() {
        _currentPoint = point;

        _rawPoints.add(point);

        if (result.accepted) {
          _filteredPoints.add(result.point!);
        }
      });

      _mapController.move(
        LatLng(point.latitude, point.longitude),
        _mapController.camera.zoom,
      );
    });
  }

  Future<void> _stopTracking() async {
    await _subscription?.cancel();
    _subscription = null;

    await _locationService.stopTracking();

    _locationFilter.reset();

    final result = await ExportService.instance.exportTrip(
      tripName: "Dubai Test",
      points: _rawPoints,
    );

    _log("Trip Exported");

    _log("JSON: ${result.jsonPath}");

    _log("GPX : ${result.gpxPath}");

    setState(() {
      _tracking = false;
    });
  }

  //---------------------------------------------------------------------------
  // Helpers
  //---------------------------------------------------------------------------

  List<LatLng> get _rawPolyline =>
      _rawPoints.map((e) => LatLng(e.latitude, e.longitude)).toList();

  List<LatLng> get _filteredPolyline =>
      _filteredPoints.map((e) => LatLng(e.latitude, e.longitude)).toList();

  //---------------------------------------------------------------------------
  // UI
  //---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Car Tracker")),
      body: Column(
        children: [
          //-------------------------------------------------------------------
          // Map
          //-------------------------------------------------------------------
          Expanded(
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: const LatLng(25.2048, 55.2708),
                initialZoom: 14,
              ),
              children: [
                //----------------------------------------------------------------
                // OpenStreetMap Tiles
                //----------------------------------------------------------------
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.example.car_tracker',
                ),

                //----------------------------------------------------------------
                // Raw Route
                //----------------------------------------------------------------

                // PolylineLayer(
                //   polylines: [
                //     Polyline(
                //       points: _rawPolyline,
                //       strokeWidth: 4,
                //       color: Colors.red,
                //     ),
                //   ],
                // ),

                // //----------------------------------------------------------------
                // // Filtered Route
                // //----------------------------------------------------------------

                // PolylineLayer(
                //   polylines: [
                //     Polyline(
                //       points: _filteredPolyline,
                //       strokeWidth: 5,
                //       color: Colors.blue,
                //     ),
                //   ],
                // ),
                PolylineLayer(
                  polylines: [
                    if (_rawPolyline.length >= 2)
                      Polyline(
                        points: _rawPolyline,
                        strokeWidth: 3,
                        color: Colors.red,
                      ),

                    if (_filteredPolyline.length >= 2)
                      Polyline(
                        points: _filteredPolyline,
                        strokeWidth: 5,
                        color: Colors.blue,
                      ),
                  ],
                ),

                //----------------------------------------------------------------
                // Current Position
                //----------------------------------------------------------------
                if (_currentPoint != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: LatLng(
                          _currentPoint!.latitude,
                          _currentPoint!.longitude,
                        ),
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
            ),
          ),

          //-------------------------------------------------------------------
          // Stats
          //-------------------------------------------------------------------
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            color: Colors.grey.shade100,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("Raw Points : ${_rawPoints.length}"),

                Text("Filtered Points : ${_filteredPoints.length}"),

                if (_currentPoint != null) ...[
                  const SizedBox(height: 10),

                  Text(
                    "Speed : ${(_currentPoint!.speed * 3.6).toStringAsFixed(1)} km/h",
                  ),

                  Text(
                    "Accuracy : ${_currentPoint!.accuracy.toStringAsFixed(1)} m",
                  ),

                  Text(
                    "Altitude : ${_currentPoint!.altitude.toStringAsFixed(1)} m",
                  ),
                ],
              ],
            ),
          ),

          //-------------------------------------------------------------------
          // Logs
          //-------------------------------------------------------------------
          Container(
            height: 120,
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.black,
              border: Border.all(color: Colors.grey),
            ),
            child: ListView.builder(
              reverse: true,
              itemCount: _logs.length,
              itemBuilder: (context, index) {
                return Text(
                  _logs[index],
                  style: const TextStyle(
                    color: Colors.green,
                    fontSize: 12,
                    fontFamily: 'monospace',
                  ),
                );
              },
            ),
          ),

          //-------------------------------------------------------------------
          // Buttons
          //-------------------------------------------------------------------
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: _tracking ? null : _startTracking,
                    child: const Text("START"),
                  ),
                ),

                const SizedBox(width: 16),

                Expanded(
                  child: ElevatedButton(
                    onPressed: _tracking ? _stopTracking : null,
                    child: const Text("STOP"),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
