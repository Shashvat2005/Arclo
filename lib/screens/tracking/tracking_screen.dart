import 'dart:async';

import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/services/export/export_service.dart';
import 'package:car_tracker/services/location_service.dart';
import 'package:car_tracker/services/permission_service.dart';
import 'package:car_tracker/screens/tracking/widgets/tracking_buttons.dart';
import 'package:car_tracker/screens/tracking/widgets/tracking_logs.dart';
import 'package:car_tracker/screens/tracking/widgets/tracking_map.dart';
import 'package:car_tracker/screens/tracking/widgets/tracking_stats.dart';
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
        '${DateTime.now().toString().substring(11, 19)}  $message',
      );

      if (_logs.length > 10) {
        _logs.removeLast();
      }
    });
  }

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
      tripName: 'Dubai Test',
      points: _rawPoints,
    );

    _log('Trip Exported');
    _log('JSON: ${result.jsonPath}');
    _log('GPX : ${result.gpxPath}');

    setState(() {
      _tracking = false;
    });
  }

  List<LatLng> get _rawPolyline =>
      _rawPoints.map((e) => LatLng(e.latitude, e.longitude)).toList();

  List<LatLng> get _filteredPolyline =>
      _filteredPoints.map((e) => LatLng(e.latitude, e.longitude)).toList();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: Text('Car Tracker', style: AppTypography.headlineSmall),
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: Column(
        children: [
          Expanded(
            child: TrackingMap(
              mapController: _mapController,
              rawPolyline: _rawPolyline,
              filteredPolyline: _filteredPolyline,
              currentPoint: _currentPoint?.latLng,
            ),
          ),
          TrackingStats(
            rawPointsCount: _rawPoints.length,
            filteredPointsCount: _filteredPoints.length,
            currentPoint: _currentPoint,
          ),
          const SizedBox(height: AppSpacing.buttonCardGap),
          TrackingLogs(logs: _logs),
          TrackingButtons(
            isTracking: _tracking,
            onStart: _startTracking,
            onStop: _stopTracking,
          ),
        ],
      ),
    );
  }
}
