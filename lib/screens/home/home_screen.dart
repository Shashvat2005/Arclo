import 'dart:async';
import 'dart:math';

import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/repository/vehicle_repository.dart';
import 'package:car_tracker/database/dao/vehicle_dao.dart';
import 'package:car_tracker/screens/home/widgets/home_bottom_card.dart';
import 'package:car_tracker/screens/home/widgets/home_map.dart';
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

  DateTime? _tripStartTime;

  String _statusMessage = 'Ready';
  bool _cardExpanded = false;
  final ValueNotifier<double> _cardHeightNotifier = ValueNotifier<double>(0.0);

  @override
  void initState() {
    super.initState();

    _cardHeightNotifier.value = 0.0;
    _cardExpanded = false;

    _loadCurrentLocation();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _locationService.dispose();
    _cardHeightNotifier.dispose();
    super.dispose();
  }

  Future<void> _loadCurrentLocation() async {
    final point = await _locationService.getCurrentLocation();

    if (!mounted || point == null) return;

    setState(() {
      _currentLocation = point;
      _currentPoint = point;
    });

    _mapController.move(point.latLng, 16);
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

    _mapController.move(point.latLng, _mapController.camera.zoom);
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

  Future<Vehicle?> _showVehicleSelectionDialog() async {
    final repo = VehicleRepository(VehicleDao());
    final vehicles = await repo.getAllVehicles();

    if (!mounted) return null;

    return showDialog<Vehicle>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _VehicleSelectionDialog(vehicles: vehicles),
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

  List<LatLng> get _rawPolyline => _rawPoints
      .map((point) => LatLng(point.latitude, point.longitude))
      .toList();

  List<LatLng> get _filteredPolyline => _filteredPoints
      .map((point) => LatLng(point.latitude, point.longitude))
      .toList();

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
              label: _paused
                  ? 'Resume drive tracking'
                  : 'Pause drive tracking',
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
    final systemBottomInset = MediaQuery.of(context).padding.bottom;

    // Navigation occupies this much space from the screen bottom.
    // Nav bar visual bottom is at systemInset + navBarBottomInset, height = navBarHeight.
    final navOccupiedBottom = systemBottomInset +
        AppSpacing.navBarBottomInset +
        AppSpacing.navBarHeight;

    // Stats card sits above the navigation with a comfortable design gap.
    final statsCardBottom = navOccupiedBottom + AppSpacing.comfortable;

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
                isTracking: _tracking,
                accuracy: _currentPoint?.accuracy ?? 0.0,
              ),
            ),
          ),
          // Stats card at bottom, positioned above navigation with intentional gap
          Positioned(
            bottom: statsCardBottom,
            left: AppSpacing.screenTight,
            right: AppSpacing.screenTight,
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
              currentSpeed: _currentPoint?.speed ?? 0.0,
              tripDuration: _tracking && _tripStartTime != null
                  ? DateTime.now().difference(_tripStartTime!)
                  : Duration.zero,
              tripDistance: _filteredPolyline.length >= 2
                  ? _calculateDistance(_filteredPolyline)
                  : 0.0,
              isTracking: _tracking,
              isStarting: _starting,
              onStartTracking: _startTracking,
              onPauseResumeTracking: _pauseOrResumeTracking,
              onStopTracking: _stopAndSaveTracking,
              onExpansionChanged: (expanded) {
                setState(() => _cardExpanded = expanded);
              },
              heightNotifier: _cardHeightNotifier,
              bearing: _currentPoint?.bearing ?? 0.0,
            ),
          ),
          // Action buttons positioned above stats card using its actual height
          AnimatedBuilder(
            animation: _cardHeightNotifier,
            builder: (context, child) {
              double cardHeight = _cardHeightNotifier.value;
              if (!cardHeight.isFinite || cardHeight <= 0) {
                cardHeight = _cardExpanded ? 120.0 : 70.0;
              }

              final actionButtonsBottom =
                  statsCardBottom + AppSpacing.buttonCardGap + cardHeight;
              // Ensure bottom is always finite to prevent NaN rendering errors
              final safeBottom = actionButtonsBottom.isFinite
                  ? actionButtonsBottom
                  : (statsCardBottom + AppSpacing.buttonCardGap + (_cardExpanded ? 120.0 : 70.0));
              return AnimatedPositioned(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                bottom: safeBottom,
                left: AppSpacing.screenTight,
                right: AppSpacing.screenTight,
                child: _buildActionButtons(isDark),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _VehicleSelectionDialog extends StatefulWidget {
  final List<Vehicle> vehicles;

  const _VehicleSelectionDialog({required this.vehicles});

  @override
  State<_VehicleSelectionDialog> createState() =>
      _VehicleSelectionDialogState();
}

class _VehicleSelectionDialogState extends State<_VehicleSelectionDialog> {
  final _newVehicleController = TextEditingController();
  bool _showNewVehicle = false;

  @override
  void dispose() {
    _newVehicleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Select Vehicle'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.vehicles.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('No vehicles added yet. Add one below.'),
              )
            else
              ...widget.vehicles.map(
                (v) => ListTile(
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.directions_car_rounded,
                      color: Color(0xFF2563EB),
                      size: 22,
                    ),
                  ),
                  title: Text(
                    v.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  onTap: () => Navigator.pop(context, v),
                ),
              ),
            const SizedBox(height: 8),
            Divider(),
            const SizedBox(height: 8),
            if (!_showNewVehicle)
              OutlinedButton.icon(
                onPressed: () => setState(() => _showNewVehicle = true),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add New Vehicle'),
              )
            else
              Column(
                children: [
                  TextField(
                    controller: _newVehicleController,
                    autofocus: true,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Vehicle Name',
                      hintText: 'e.g., Toyota Camry',
                    ),
                    onSubmitted: (_) => _addVehicle(),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () =>
                              setState(() => _showNewVehicle = false),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          onPressed: _addVehicle,
                          child: const Text('Add'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
          ],
        ),
      ),
      actions: [
        if (!_showNewVehicle && widget.vehicles.isEmpty)
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
      ],
    );
  }

  void _addVehicle() {
    final name = _newVehicleController.text.trim();
    if (name.isNotEmpty) {
      final repo = VehicleRepository(VehicleDao());
      final newVehicle = Vehicle(name: name);
      repo.addVehicle(newVehicle).then((id) {
        if (mounted) {
          Navigator.pop(context, newVehicle.copyWith(id: id));
        }
      });
    }
  }
}
