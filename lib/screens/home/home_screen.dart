import 'dart:async';

import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/enums/navigation_page.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/screens/home/widgets/home_bottom_card.dart';
import 'package:car_tracker/screens/home/widgets/home_map.dart';
import 'package:car_tracker/screens/Navigation/Navigation.dart';
import 'package:car_tracker/screens/home/widgets/record_button.dart';
import 'package:car_tracker/services/location_service.dart';
import 'package:car_tracker/services/permission_service.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {

  final MapController _mapController = MapController();

  final LocationService _locationService = LocationService();
  final PermissionService _permissionService = PermissionService();
  final LocationFilter _locationFilter = LocationFilter();

  StreamSubscription<LocationPoint>? _subscription;

  LocationPoint? _currentLocation;
  LocationPoint? _currentPoint;

  final List<LocationPoint> _rawPoints = [];
  final List<LocationPoint> _filteredPoints = [];

  bool _tracking = false;
  bool _starting = false;
  bool _paused = false;
  bool _stopping = false;

  String _statusMessage = 'Ready';

  @override
  void initState() {
    super.initState();

    _loadCurrentLocation();
  }

  Future<void> _loadCurrentLocation() async {
    final point = await _locationService.getCurrentLocation();

    if (!mounted || point == null) return;

    setState(() {
      _currentLocation = point;
      _currentPoint = point;
    });

    _mapController.move(
      point.latLng,
      16,
    );
  }

  void _listenForLocationUpdates() {
    _subscription = _locationService.stream.listen(
      _onLocationReceived,
      onError: (_) {
        if (mounted) setState(() => _statusMessage = 'GPS connection lost');
      },
    );
  }

  Future<void> _onLocationReceived(LocationPoint point) async {
    final result = _locationFilter.process(point);

    if (!mounted) return;

    //----------------------------------------------------------
    // Update UI with raw point
    //----------------------------------------------------------

    setState(() {
      _currentPoint = point;
      _rawPoints.add(point);
    });

    //----------------------------------------------------------
    // Save accepted point
    //----------------------------------------------------------

    if (result.accepted) {
      try {
        final savedPoint = await TripService.instance.savePoint(result.point!);

        if (!mounted) return;

        setState(() {
          _filteredPoints.add(savedPoint);
        });
      } catch (e) {
        debugPrint('Failed to save point: $e');
      }
    }

    //----------------------------------------------------------
    // Follow current location
    //----------------------------------------------------------

    _mapController.move(
      point.latLng,
      _mapController.camera.zoom,
    );
  }

  Future<void> _startTracking() async {
    if (_tracking || _starting || _stopping) return;

    setState(() {
      _starting = true;
      _statusMessage = 'Preparing GPS';

      _rawPoints.clear();
      _filteredPoints.clear();

      _locationFilter.reset();
      _paused = false;
    });

    //----------------------------------------------------------
    // Check permissions
    //----------------------------------------------------------

    final granted = await _permissionService.prepareForTracking();

    if (!mounted) return;

    if (!granted) {
      setState(() {
        _starting = false;
        _statusMessage = 'Location permission required';
      });
      return;
    }

    //----------------------------------------------------------
    // Get current location
    //----------------------------------------------------------

    final startPoint = await _locationService.getCurrentLocation();

    if (!mounted || startPoint == null) {
      setState(() {
        _starting = false;
        _statusMessage = 'Unable to get current location';
      });
      return;
    }

    //----------------------------------------------------------
    // Create trip
    //----------------------------------------------------------

    try {
      await TripService.instance.startTrip(
        name: 'Drive ${DateTime.now()}',
        startPoint: startPoint,
      );
    } catch (e) {
      debugPrint('Failed to create trip: $e');

      if (!mounted) return;

      setState(() {
        _starting = false;
        _statusMessage = 'Unable to create trip';
      });

      return;
    }

    //----------------------------------------------------------
    // Listen for GPS updates
    //----------------------------------------------------------

    _listenForLocationUpdates();

    try {
      await _locationService.startTracking();
    } catch (e) {
      debugPrint('Failed to start tracking: $e');

      await _subscription?.cancel();
      _subscription = null;

      if (!mounted) return;

      setState(() {
        _starting = false;
        _statusMessage = 'Unable to start GPS';
      });

      return;
    }

    //----------------------------------------------------------
    // Update UI
    //----------------------------------------------------------

    if (!mounted) return;

    setState(() {
      _tracking = true;
      _starting = false;
      _statusMessage = 'Tracking';

      _currentPoint = startPoint;
      _currentLocation = startPoint;
    });
  }

  Future<void> _pauseOrResumeTracking() async {
    if (!_tracking || _stopping) return;

    if (!_paused) {
      await _subscription?.cancel();
      _subscription = null;
      await _locationService.stopTracking();
      if (!mounted) return;
      setState(() {
        _paused = true;
        _statusMessage = 'Paused';
      });
      return;
    }

    setState(() => _statusMessage = 'Resuming GPS');
    _listenForLocationUpdates();
    try {
      await _locationService.startTracking();
    } catch (_) {
      await _subscription?.cancel();
      _subscription = null;
      if (!mounted) return;
      setState(() => _statusMessage = 'Unable to resume GPS');
      return;
    }

    if (!mounted) return;
    setState(() {
      _paused = false;
      _statusMessage = 'Tracking';
    });
  }

  Future<void> _stopAndSaveTracking() async {
    if (!_tracking || _stopping) return;

    setState(() {
      _stopping = true;
      _statusMessage = 'Saving trip';
    });

    await _subscription?.cancel();
    _subscription = null;
    await _locationService.stopTracking();

    var saved = false;
    try {
      if (_rawPoints.isNotEmpty) {
        await TripService.instance.finishTrip(endPoint: _currentPoint!,);
        saved = true;
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _tracking = false;
        _paused = false;
        _stopping = false;
        _statusMessage = 'Trip save failed';
      });
      return;
    }

    if (!mounted) return;
    setState(() {
      _tracking = false;
      _starting = false;
      _paused = false;
      _stopping = false;
      _statusMessage = saved ? 'Trip saved' : 'No route points to save';
    });
  }

  List<LatLng> get _rawPolyline => _rawPoints
      .map((point) => LatLng(point.latitude, point.longitude))
      .toList();

  List<LatLng> get _filteredPolyline => _filteredPoints
      .map((point) => LatLng(point.latitude, point.longitude))
      .toList();

  @override
  void dispose() {
    _subscription?.cancel();
    _locationService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: HomeMap(
                mapController: _mapController,
                rawPolyline: _rawPolyline,
                filteredPolyline: _filteredPolyline,
                currentPoint: _currentPoint,
                initialLocation: _currentLocation,
              ),
            ),
          ),
          if (!_tracking && !_starting)
            Positioned(
              bottom: 165,
              right: 18,
              child: TrackingActionButton(
                label: "Start drive tracking",
                icon: Icons.play_arrow,
                color: const Color(0xFF2563EB).withAlpha(200),
                onTap: _startTracking,
              ),
            ),
          if (_tracking)
            Positioned(
              bottom: 165,
              right: 64,
              child: TrackingActionButton(
                label: _paused
                    ? 'Resume drive tracking'
                    : 'Pause drive tracking',
                icon: _paused ? Icons.play_arrow : Icons.pause,
                color: const Color(0xFFF59E0B),
                onTap: _pauseOrResumeTracking,
              ),
            ),
          if (_tracking)
            Positioned(
              bottom: 165,
              right: 18,
              child: TrackingActionButton(
                label: 'Stop and save drive tracking',
                icon: Icons.close,
                color: Colors.red,
                onTap: _stopAndSaveTracking,
              ),
            ),
          Positioned(
            bottom: 100,
            left: 12,
            right: 12,
            child: HomeBottomCard(
              isDark: isDark,
              status: _statusMessage,
              isPaused: _paused,
              gpsAccuracy: _currentPoint == null
                  ? 'Waiting'
                  : '${_currentPoint!.accuracy.toStringAsFixed(0)} m',
              altitude: _currentPoint == null
                  ? '—'
                  : '${_currentPoint!.altitude.toStringAsFixed(0)} m',
              coordinates: _currentPoint == null
                  ? 'Waiting'
                  : '${_currentPoint!.latitude.toStringAsFixed(4)}, '
                        '${_currentPoint!.longitude.toStringAsFixed(4)}',
            ),
          ),
          Positioned(
            bottom: 0,
            left: 12,
            right: 12,
            child: Navigation(
              isDark: isDark,
              currentPage: NavigationPage.home,
            ),
          ),
        ],
      ),
    );
  }
}
