import 'dart:async';

import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/services/permission_service.dart';
import 'package:flutter/material.dart';

import '../services/location_service.dart';
import '../models/location_point.dart';

class LocationTestScreen extends StatefulWidget {
  const LocationTestScreen({super.key});

  @override
  State<LocationTestScreen> createState() => _LocationTestScreenState();
}

class _LocationTestScreenState extends State<LocationTestScreen> {
  final LocationService _locationService = LocationService();
  final LocationFilter _locationFilter = LocationFilter();

  StreamSubscription<LocationPoint>? _subscription;

  String _status = "Press Start";

  @override
  void dispose() {
    _subscription?.cancel();
    _locationService.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final permissionService = PermissionService();

    final ready = await permissionService.prepareForTracking();

    if (!ready) {
      setState(() {
        _status = "Location permission denied.";
      });
      return;
    }

    await _locationService.startTracking();

    _subscription = _locationService.stream.listen((point) {
      final result = _locationFilter.process(point);

      print("Filter Result: ${result.type}");

      // if (!result.accepted) {
      //   return;
      // }

      // final filteredPoint = result.point!;
      final filteredPoint = point;

      print(filteredPoint.toMap());

      setState(() {
        _status = '''
    Lat: ${filteredPoint.latitude}
    Lon: ${filteredPoint.longitude}

    Speed: ${(filteredPoint.speed * 3.6).toStringAsFixed(1)} km/h

    Altitude: ${filteredPoint.altitude.toStringAsFixed(1)} m

    Accuracy: ${filteredPoint.accuracy.toStringAsFixed(1)} m
    ''';
      });
    });
  }

  Future<void> _stop() async {
    await _subscription?.cancel();
    await _locationService.stopTracking();
    _locationFilter.reset();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Location Test"),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            ElevatedButton(
              onPressed: _start,
              child: const Text("Start Tracking"),
            ),
            ElevatedButton(
              onPressed: _stop,
              child: const Text("Stop Tracking"),
            ),
            const SizedBox(height: 20),
            Text(_status),
          ],
        ),
      ),
    );
  }
}