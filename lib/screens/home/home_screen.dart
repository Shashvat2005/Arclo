import 'dart:async';

import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/screens/home/widgets/home_map.dart';
import 'package:car_tracker/services/export/export_service.dart';
import 'package:car_tracker/services/location_service.dart';
import 'package:car_tracker/services/permission_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.userName = 'Driver', this.initialLocation});

  final String userName;
  final LatLng? initialLocation;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final MapController _mapController = MapController();

  final LocationService _locationService = LocationService();
  final PermissionService _permissionService = PermissionService();
  final LocationFilter _locationFilter = LocationFilter();

  StreamSubscription<LocationPoint>? _subscription;

  final List<LocationPoint> _rawPoints = [];
  final List<LocationPoint> _filteredPoints = [];

  LocationPoint? _currentPoint;

  bool _tracking = false;
  bool _starting = false;
  bool _paused = false;
  bool _stopping = false;
  String _statusMessage = 'Ready';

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

    final granted = await _permissionService.prepareForTracking();

    if (!mounted) return;

    if (!granted) {
      setState(() {
        _starting = false;
        _statusMessage = 'Location permission required';
      });
      return;
    }

    _listenForLocationUpdates();

    try {
      await _locationService.startTracking();
    } catch (_) {
      await _subscription?.cancel();
      _subscription = null;
      if (!mounted) return;
      setState(() {
        _starting = false;
        _statusMessage = 'Unable to start GPS';
      });
      return;
    }

    if (!mounted) return;

    setState(() {
      _tracking = true;
      _starting = false;
      _statusMessage = 'Tracking';
    });
  }

  void _listenForLocationUpdates() {
    _subscription = _locationService.stream.listen(
      _onLocationReceived,
      onError: (_) {
        if (!mounted) return;
        setState(() => _statusMessage = 'GPS connection lost');
      },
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
      setState(() {
        _statusMessage = 'Unable to resume GPS';
      });
      return;
    }

    if (!mounted) return;

    setState(() {
      _paused = false;
      _statusMessage = 'Tracking';
    });
  }

  void _onLocationReceived(LocationPoint point) {
    final result = _locationFilter.process(point);

    if (!mounted) return;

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
        await ExportService.instance.exportTrip(
          tripName: 'Drive ${DateTime.now().toIso8601String()}',
          points: List.unmodifiable(_rawPoints),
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
      _statusMessage = saved ? 'Trip saved' : 'No route points to save';
    });
  }

  List<LatLng> get _rawPolyline =>
      _rawPoints.map((e) => LatLng(e.latitude, e.longitude)).toList();

  List<LatLng> get _filteredPolyline =>
      _filteredPoints.map((e) => LatLng(e.latitude, e.longitude)).toList();

  LatLng? get _currentLatLng => _currentPoint == null
      ? null
      : LatLng(_currentPoint!.latitude, _currentPoint!.longitude);

  @override
  void dispose() {
    _subscription?.cancel();
    _locationService.stopTracking();
    _locationService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: Stack(
        children: [
          Column(
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 48, 20, 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,

                        children: [
                          Text(
                            'Good Evening',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: isDark
                                  ? Colors.grey[400]
                                  : const Color(0xFF64748B),
                            ),
                          ),

                          const SizedBox(height: 2),

                          Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.green,
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.green,
                                      blurRadius: 8,
                                      spreadRadius: 0,
                                    ),
                                  ],
                                ),
                              ),

                              const SizedBox(width: 6),

                              Text(
                                widget.userName,
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF1E293B),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    // Icons
                    _HeaderIconButton(
                      icon: Icons.search,
                      onTap: () {},
                      isDark: isDark,
                    ),

                    const SizedBox(width: 6),

                    _HeaderIconButton(
                      icon: Icons.settings_outlined,
                      onTap: () {},
                      isDark: isDark,
                    ),

                    const SizedBox(width: 6),

                    _HeaderIconButton(
                      icon: Icons.notifications_outlined,
                      onTap: () {},
                      isDark: isDark,
                      showBadge: true,
                    ),
                  ],
                ),
              ),
              // Map (70% of screen)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: HomeMap(
                      mapController: _mapController,
                      rawPolyline: _rawPolyline,
                      filteredPolyline: _filteredPolyline,
                      currentPoint: _currentLatLng,
                      initialLocation: widget.initialLocation,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (!_tracking && !_starting)
            Positioned(
              bottom: 180,
              left: 0,
              right: 0,
              child: Center(
                child: GestureDetector(
                  onTap: _startTracking,
                  child: Container(
                    width: 170,
                    height: 56,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(28),
                      gradient: const LinearGradient(
                        colors: [Color(0xFF2563EB), Color(0xFF1D4ED8)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF2563EB).withValues(alpha: 0.4),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 28,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'START DRIVE',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (_tracking)
            Positioned(
              bottom: 165,
              right: 64,
              child: Semantics(
                button: true,
                label: _paused
                    ? 'Resume drive tracking'
                    : 'Pause drive tracking',
                child: GestureDetector(
                  onTap: _pauseOrResumeTracking,
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: const BoxDecoration(
                      color: Color(0xFFF59E0B),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _paused ? Icons.play_arrow : Icons.pause,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ),
          if (_tracking)
            Positioned(
              bottom: 165,
              right: 18,
              child: Semantics(
                button: true,
                label: 'Stop and save drive tracking',
                child: GestureDetector(
                  onTap: _stopAndSaveTracking,
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: const BoxDecoration(
                      color: Colors.red,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.close,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ),
          // Bottom Info Card
          Positioned(
            bottom: 100,
            left: 12,
            right: 12,
            child: _BottomInfoCard(
              isDark: isDark,
              status: _statusMessage,
              isTracking: _tracking,
              isPaused: _paused,
              gpsAccuracy: _currentPoint == null
                  ? 'Waiting'
                  : '${_currentPoint!.accuracy.toStringAsFixed(0)} m',
              altitude: _currentPoint == null
                  ? '—'
                  : '${_currentPoint!.altitude.toStringAsFixed(0)} m',
            ),
          ),
          // Bottom Navigation
          Positioned(
            bottom: 0,
            left: 12,
            right: 12,
            child: _BottomNavigation(isDark: isDark),
          ),
        ],
      ),
    );
  }
}

// Header icon button widget
class _HeaderIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool isDark;
  final bool showBadge;

  const _HeaderIconButton({
    required this.icon,
    required this.onTap,
    required this.isDark,
    this.showBadge = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: isDark
              ? const Color(0xFF1E1E1E).withValues(alpha: 0.85)
              : Colors.white.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Stack(
          children: [
            Center(
              child: Icon(
                icon,
                size: 18,
                color: isDark ? Colors.grey[300] : const Color(0xFF475569),
              ),
            ),
            if (showBadge)
              Positioned(
                top: 8,
                right: 8,
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.red,
                    border: Border.all(
                      color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                      width: 2,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// Bottom Info Card
class _BottomInfoCard extends StatelessWidget {
  final bool isDark;
  final String status;
  final bool isTracking;
  final bool isPaused;
  final String gpsAccuracy;
  final String altitude;

  const _BottomInfoCard({
    required this.isDark,
    required this.status,
    required this.isTracking,
    required this.isPaused,
    required this.gpsAccuracy,
    required this.altitude,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: const ColorFilter.mode(
          Colors.transparent,
          BlendMode.srcOver,
        ), // Placeholder
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: isDark
                ? const Color(0xFF1C1C1E).withValues(alpha: 0.88)
                : Colors.white.withValues(alpha: 0.88),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.white.withValues(alpha: 0.5),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 20,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _InfoItem(label: 'GPS', value: gpsAccuracy, isDark: isDark),
              _InfoItem(label: 'Altitude', value: altitude, isDark: isDark),
              _InfoItem(
                label: 'Status',
                value: status,
                isDark: isDark,
                isStatus: true,
                statusColor: isPaused
                    ? const Color(0xFFF59E0B)
                    : isTracking
                    ? Colors.green
                    : Colors.green,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoItem extends StatelessWidget {
  final String label;
  final String value;
  final bool isDark;
  final bool isStatus;
  final Color statusColor;
  const _InfoItem({
    required this.label,
    required this.value,
    required this.isDark,
    this.isStatus = false,
    this.statusColor = Colors.green,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w500,
            color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
            letterSpacing: 0.3,
          ),
        ),
        const SizedBox(height: 3),
        if (isStatus)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: statusColor,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                value,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: statusColor,
                ),
              ),
            ],
          )
        else
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : const Color(0xFF1E293B),
            ),
          ),
      ],
    );
  }
}

// Bottom Navigation
class _BottomNavigation extends StatelessWidget {
  final bool isDark;
  const _BottomNavigation({required this.isDark});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.only(
        topLeft: Radius.circular(24),
        topRight: Radius.circular(24),
        bottomLeft: Radius.circular(20),
        bottomRight: Radius.circular(20),
      ),
      child: BackdropFilter(
        filter: const ColorFilter.mode(Colors.transparent, BlendMode.srcOver),
        child: Container(
          height: 80,
          decoration: BoxDecoration(
            color: isDark
                ? const Color(0xFF1C1C1E).withValues(alpha: 0.9)
                : Colors.white.withValues(alpha: 0.9),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.06)
                  : Colors.white.withValues(alpha: 0.6),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 15,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _NavItem(
                icon: Icons.home_filled,
                label: 'Home',
                isSelected: true,
                isDark: isDark,
              ),
              _NavItem(
                icon: Icons.map_outlined,
                label: 'Trips',
                isDark: isDark,
              ),
              _NavItem(
                icon: Icons.directions_car_filled_outlined,
                label: 'Vehicles',
                isDark: isDark,
              ),
              _NavItem(
                icon: Icons.settings_outlined,
                label: 'Settings',
                isDark: isDark,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final bool isDark;

  const _NavItem({
    required this.icon,
    required this.label,
    this.isSelected = false,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (isSelected)
          Container(
            width: 24,
            height: 3,
            decoration: const BoxDecoration(
              color: Color(0xFF2563EB),
              borderRadius: BorderRadius.only(
                bottomLeft: Radius.circular(3),
                bottomRight: Radius.circular(3),
              ),
            ),
          )
        else
          const SizedBox(height: 3),
        const SizedBox(height: 5),
        Icon(
          icon,
          size: 22,
          color: isSelected
              ? const Color(0xFF2563EB)
              : (isDark ? Colors.grey[500] : const Color(0xFF94A3B8)),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: isSelected
                ? const Color(0xFF2563EB)
                : (isDark ? Colors.grey[500] : const Color(0xFF94A3B8)),
          ),
        ),
      ],
    );
  }
}
