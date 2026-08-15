import 'dart:async';
import 'dart:math';

import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/screens/home/widgets/home_bottom_card.dart';
import 'package:car_tracker/screens/home/widgets/home_map.dart';
import 'package:car_tracker/screens/home/widgets/record_button.dart';
import 'package:car_tracker/screens/home/widgets/vehicle/vehicle_select_dialog.dart';
import 'package:car_tracker/services/location_service.dart';
import 'package:car_tracker/services/permission_service.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:car_tracker/utils/finite_value.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:car_tracker/services/compass_service.dart';
import 'package:car_tracker/screens/home/widgets/compass_widget.dart';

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

  DateTime? _tripStartTime;

  String _statusMessage = 'Ready';

  StreamSubscription<double>? _compassSubscription;
  double _heading = 0;

  @override
  void initState() {
    super.initState();

    _loadCurrentLocation();
    _startCompass();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _compassSubscription?.cancel();

    _locationService.dispose();
    super.dispose();
  }

  void _startCompass() {
    _compassSubscription =
        CompassService.instance.headingStream.listen((heading) {
      if (!mounted) return;

      setState(() {
        _heading = heading;
      });
    });
  }

  Future<void> _loadCurrentLocation() async {
    final point = await _locationService.getCurrentLocation();

    if (!mounted || point == null) return;

    setState(() {
      _currentLocation = point;
      _currentPoint = point;
    });

    final latLng = _safeLatLng(point);
    if (latLng != null) {
      _mapController.move(latLng, 16);
    }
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

    final latLng = _safeLatLng(point);
    if (latLng != null) {
      _mapController.move(latLng, _mapController.camera.zoom);
    }
  }

  Future<void> _startTracking() async {
    if (_tracking || _starting || _stopping) return;

    //----------------------------------------------------------
    // Select vehicle first
    //----------------------------------------------------------

    final vehicle = await _showVehicleSelectionDialog();
    if (!mounted || vehicle == null) {
      setState(() {
        _starting = false;
        _statusMessage = 'Ready';
      });
      return;
    }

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
    // Create trip with selected vehicle
    //----------------------------------------------------------

    try {
      await TripService.instance.startTrip(
        name: '',
        startPoint: startPoint,
        vehicleId: vehicle.id!,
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
      _tripStartTime = DateTime.now();

      _currentPoint = startPoint;
      _currentLocation = startPoint;
    });
  }

  /// Asks which vehicle to record with.
  ///
  /// Returns null when the user cancels, which [_startTracking] already treats
  /// as "do not start". The sheet pre-selects the default vehicle so the usual
  /// case is a single confirming tap.
  Future<Vehicle?> _showVehicleSelectionDialog() async {
    final service = VehicleService.instance;
    final vehicles = await service.getVehicles();
    final suggested = await service.suggestedVehicle();

    if (!mounted) return null;

    return showVehicleSelector(
      context,
      vehicles: vehicles,
      initialSelection: suggested,
    );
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

    // Show dialog to get trip name before saving
    final tripName = await _showTripNameDialog();
    if (!mounted) return;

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
        await TripService.instance.finishTrip(
          endPoint: _currentPoint!,
          tripName: tripName,
        );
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
      _tripStartTime = null;
      _statusMessage = saved ? 'Trip saved' : 'No route points to save';
    });
  }

  double _calculateDistance(List<LatLng> points) {
    if (points.length < 2) return 0.0;
    double distance = 0.0;
    for (int i = 1; i < points.length; i++) {
      distance += _distanceBetween(points[i - 1], points[i]);
    }
    return distance;
  }

  double _distanceBetween(LatLng a, LatLng b) {
    const double earthRadius = 6371000.0;
    final lat1 = _toRadians(a.latitude);
    final lat2 = _toRadians(b.latitude);
    final deltaLat = _toRadians(b.latitude - a.latitude);
    final deltaLon = _toRadians(b.longitude - a.longitude);

    final sinDeltaLat = sin(deltaLat / 2);
    final sinDeltaLon = sin(deltaLon / 2);
    final aVal =
        sinDeltaLat * sinDeltaLat +
        cos(lat1) * cos(lat2) * sinDeltaLon * sinDeltaLon;
    final c = 2 * atan2(sqrt(aVal), sqrt(1 - aVal));

    return earthRadius * c;
  }

  double _toRadians(double degrees) => degrees * 3.141592653589793 / 180;

  Future<String?> _showTripNameDialog() async {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Save Trip'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Trip Name (optional)',
            hintText: 'e.g., Morning commute, Road trip...',
          ),
          autofocus: true,
          textCapitalization: TextCapitalization.words,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('Skip'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  List<LatLng> get _rawPolyline =>
      _rawPoints.map(_safeLatLng).whereType<LatLng>().toList();

  List<LatLng> get _filteredPolyline =>
      _filteredPoints.map(_safeLatLng).whereType<LatLng>().toList();

  LatLng? _safeLatLng(LocationPoint? point) {
    if (point == null ||
        !FiniteValue.isFiniteNumber(point.latitude) ||
        !FiniteValue.isFiniteNumber(point.longitude)) {
      return null;
    }

    return LatLng(point.latitude, point.longitude);
  }

  String _formatWholeNumber(num? value, {String fallback = '—'}) {
    if (!FiniteValue.isFiniteNumber(value)) return fallback;
    return FiniteValue.doubleValue(value).toStringAsFixed(0);
  }

  String _formatCoordinate(LocationPoint? point) {
    if (point == null) return 'Waiting';
    final lat = point.latitude;
    final lng = point.longitude;
    if (!FiniteValue.isFiniteNumber(lat) || !FiniteValue.isFiniteNumber(lng)) {
      return 'Waiting';
    }
    return '${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}';
  }

  Widget _buildActionButtons(bool isDark) {
    if (!_tracking && !_starting) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          TrackingActionButton(
            label: "Start drive tracking",
            icon: Icons.play_arrow,
            color: const Color(0xFF2563EB).withAlpha(200),
            onTap: _startTracking,
          ),
        ],
      );
    }

    if (_tracking) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (!_starting)
            TrackingActionButton(
              label: _paused ? 'Resume drive tracking' : 'Pause drive tracking',
              icon: _paused ? Icons.play_arrow : Icons.pause,
              color: const Color(0xFFF59E0B),
              onTap: _pauseOrResumeTracking,
            ),
          if (!_starting) const SizedBox(width: 46),
          TrackingActionButton(
            label: 'Stop and save drive tracking',
            icon: Icons.close,
            color: Colors.red,
            onTap: _stopAndSaveTracking,
          ),
        ],
      );
    }

    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final mediaQuery = MediaQuery.of(context);
    final systemBottomInset = mediaQuery.padding.bottom;
    final bottomInset =
        systemBottomInset +
        AppSpacing.navBarBottomInset +
        AppSpacing.navBarHeight +
        AppSpacing.comfortable;
    final currentPoint = _currentPoint;
    final safeAccuracy = FiniteValue.doubleValue(
      currentPoint?.accuracy,
      min: 0,
    );
    final safeAltitude = _formatWholeNumber(currentPoint?.altitude);
    final safeSpeed = FiniteValue.doubleValue(currentPoint?.speed, min: 0);
    final safeBearing = FiniteValue.doubleValue(currentPoint?.bearing, min: 0);
    final safeCoordinates = _formatCoordinate(currentPoint);
    final safeGpsAccuracy = currentPoint == null
        ? 'Waiting'
        : '${_formatWholeNumber(currentPoint.accuracy, fallback: '0')} m';
    final safeAltitudeText = currentPoint == null ? '—' : '$safeAltitude m';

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
                currentPoint: currentPoint,
                initialLocation: _currentLocation,
                isTracking: _tracking,
                accuracy: safeAccuracy,
              ),
            ),
          ),
          Positioned(
            top: 50,
            right: 16,
            child: CompassWidget(
              heading: _heading,
            ),
          ),
          // Anchored above the nav bar. The column is bottom-aligned and sized
          // to its children, so the card grows upward as it expands and the
          // action buttons ride along with a constant gap.
          Positioned(
            bottom: bottomInset,
            left: AppSpacing.screenTight,
            right: AppSpacing.screenTight,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildActionButtons(isDark),
                const SizedBox(height: AppSpacing.buttonCardGap),
                HomeBottomCard(
                  isDark: isDark,
                  status: _statusMessage,
                  isPaused: _paused,
                  gpsAccuracy: safeGpsAccuracy,
                  altitude: safeAltitudeText,
                  coordinates: safeCoordinates,
                  currentSpeed: safeSpeed,
                  tripDuration: _tracking && _tripStartTime != null
                      ? DateTime.now().difference(_tripStartTime!)
                      : Duration.zero,
                  tripDistance: _filteredPolyline.length >= 2
                      ? _calculateDistance(_filteredPolyline)
                      : 0.0,
                  bearing: safeBearing,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
