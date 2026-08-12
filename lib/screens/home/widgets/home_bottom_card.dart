import 'dart:ui';

import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:flutter/material.dart';

class HomeBottomCard extends StatefulWidget {
  const HomeBottomCard({
    super.key,
    required this.isDark,
    required this.status,
    required this.isPaused,
    required this.gpsAccuracy,
    required this.altitude,
    required this.coordinates,
    required this.currentSpeed,
    required this.tripDuration,
    required this.tripDistance,
    required this.isTracking,
    required this.isStarting,
    required this.onStartTracking,
    required this.onPauseResumeTracking,
    required this.onStopTracking,
    required this.bearing,
  });

  final bool isDark;
  final String status;
  final bool isPaused;
  final String gpsAccuracy;
  final String altitude;
  final String coordinates;
  final double currentSpeed;
  final Duration tripDuration;
  final double tripDistance;
  final bool isTracking;
  final bool isStarting;
  final VoidCallback onStartTracking;
  final VoidCallback onPauseResumeTracking;
  final VoidCallback onStopTracking;
  final double bearing;

  @override
  State<HomeBottomCard> createState() => _HomeBottomCardState();
}

class _HomeBottomCardState extends State<HomeBottomCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _heightAnimation;
  late final Animation<double> _opacityAnimation;
  bool _expanded = false;
  bool _reduceMotion = false;

  String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);
    if (hours > 0) {
      return '${hours}h ${minutes.toString().padLeft(2, '0')}m';
    }
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1),
    );
    _heightAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(_controller);
    _opacityAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(_controller);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.of(context).disableAnimations;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggleExpanded() {
    setState(() {
      _expanded = !_expanded;
      _animateExpansion();
    });
  }

  void _animateExpansion() {
    final sheetSpec = AppMotion.sheet.resolveReduced(_reduceMotion);

    if (_reduceMotion) {
      _controller.value = _expanded ? 1.0 : 0.0;
      return;
    }

    final simulation = sheetSpec.simulation(
      from: _controller.value,
      to: _expanded ? 1.0 : 0.0,
    );
    _controller.animateWith(simulation);
  }

  @override
  Widget build(BuildContext context) {
    final glassBase = widget.isDark
        ? const Color(0xFF172033).withValues(alpha: 0.52)
        : const Color(0xFFEAF4FF).withValues(alpha: 0.22);

    return Semantics(
      label: 'Trip details',
      child: GestureDetector(
        onTap: _toggleExpanded,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppRadii.xl),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                return Container(
                  decoration: BoxDecoration(
                    color: glassBase,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: widget.isDark
                          ? [
                              Colors.white.withValues(alpha: 0.18),
                              const Color(0xFF101827).withValues(alpha: 0.42),
                            ]
                          : [
                              Colors.white.withValues(alpha: 0.60),
                              const Color(0xFFBDD7F4).withValues(alpha: 0.18),
                            ],
                    ),
                    borderRadius: BorderRadius.circular(AppRadii.xl),
                    border: Border.all(
                      color: Colors.white.withValues(
                        alpha: widget.isDark ? 0.22 : 0.72,
                      ),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF1E3A5F).withValues(alpha: 0.20),
                        blurRadius: 28,
                        offset: const Offset(0, 14),
                      ),
                      BoxShadow(
                        color: Colors.white.withValues(alpha: 0.24),
                        blurRadius: 1,
                        offset: const Offset(0, -1),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _CompactStatsRow(
                        isDark: widget.isDark,
                        currentSpeed: widget.currentSpeed,
                        status: widget.status,
                        isPaused: widget.isPaused,
                        tripDuration: widget.tripDuration,
                        tripDistance: widget.tripDistance,
                        bearing: widget.bearing,
                        formatDuration: _formatDuration,
                      ),
                      AnimatedBuilder(
                      animation: _controller,
                      builder: (context, child) {
                        return ClipRect(
                          child: Align(
                            alignment: Alignment.topCenter,
                            heightFactor: _heightAnimation.value,
                            child: Opacity(
                              opacity: _opacityAnimation.value,
                              child: child,
                            ),
                          ),
                        );
                      },
                      child: _ExpandedStatsSection(
                        isDark: widget.isDark,
                        gpsAccuracy: widget.gpsAccuracy,
                        altitude: widget.altitude,
                        coordinates: widget.coordinates,
                      ),
                    ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactStatsRow extends StatelessWidget {
  const _CompactStatsRow({
    required this.isDark,
    required this.currentSpeed,
    required this.status,
    required this.isPaused,
    required this.tripDuration,
    required this.tripDistance,
    required this.bearing,
    required this.formatDuration,
  });

  final bool isDark;
  final double currentSpeed;
  final String status;
  final bool isPaused;
  final Duration tripDuration;
  final double tripDistance;
  final double bearing;
  final String Function(Duration) formatDuration;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _CompactInfoItem(
            label: 'Speed',
            value: '${(currentSpeed * 3.6).toStringAsFixed(1)} km/h',
            isDark: isDark,
            icon: Icons.speed_rounded,
          ),
          _CompactInfoItem(
            label: 'Status',
            value: status,
            isDark: isDark,
            isStatus: true,
            statusColor: isPaused ? const Color(0xFFF59E0B) : Colors.green,
            icon: Icons.circle_rounded,
          ),
          _CompactInfoItem(
            label: 'Duration',
            value: formatDuration(tripDuration),
            isDark: isDark,
            icon: Icons.timer_rounded,
          ),
          _CompactInfoItem(
            label: 'Distance',
            value: '${(tripDistance / 1000).toStringAsFixed(1)} km',
            isDark: isDark,
            icon: Icons.straighten_rounded,
          ),
          _CompactInfoItem(
            label: 'Bearing',
            value: bearing != 0 ? '${bearing.toStringAsFixed(0)}°' : 'N',
            isDark: isDark,
            icon: Icons.compass_calibration_rounded,
          ),
        ],
      ),
    );
  }
}

class _CompactInfoItem extends StatelessWidget {
  const _CompactInfoItem({
    required this.label,
    required this.value,
    required this.isDark,
    this.isStatus = false,
    this.statusColor = Colors.green,
    required this.icon,
  });

  final String label;
  final String value;
  final bool isDark;
  final bool isStatus;
  final Color statusColor;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final valueColor = isStatus
        ? statusColor
        : isDark
            ? Colors.white
            : const Color(0xFF1E293B);
    final labelColor = isDark ? const Color(0xFF64748B) : const Color(0xFF64748B);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 16,
          color: labelColor.withValues(alpha: 0.7),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.w500,
            color: labelColor,
            letterSpacing: 0.2,
          ),
        ),
        const SizedBox(height: 2),
        if (isStatus)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: statusColor,
                ),
              ),
              const SizedBox(width: 3),
              Text(
                value,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: valueColor,
                ),
              ),
            ],
          )
        else
          Text(
            value,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
      ],
    );
  }
}

class _ExpandedStatsSection extends StatelessWidget {
  const _ExpandedStatsSection({
    required this.isDark,
    required this.gpsAccuracy,
    required this.altitude,
    required this.coordinates,
  });

  final bool isDark;
  final String gpsAccuracy;
  final String altitude;
  final String coordinates;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        children: [
          Divider(
            height: 1,
            color: Colors.white.withValues(alpha: 0.22),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _ExpandedInfoItem(
                label: 'Accuracy',
                value: gpsAccuracy,
                isDark: isDark,
                icon: Icons.gps_fixed_rounded,
              ),
              _ExpandedInfoItem(
                label: 'Elevation',
                value: altitude,
                isDark: isDark,
                icon: Icons.terrain_rounded,
              ),
              _ExpandedInfoItem(
                label: 'Coordinates',
                value: coordinates,
                isDark: isDark,
                icon: Icons.location_on_rounded,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: 28,
            height: 4,
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.2)
                  : Colors.black.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpandedInfoItem extends StatelessWidget {
  const _ExpandedInfoItem({
    required this.label,
    required this.value,
    required this.isDark,
    required this.icon,
  });

  final String label;
  final String value;
  final bool isDark;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final valueColor = isDark ? Colors.white : const Color(0xFF1E293B);
    final labelColor = isDark ? const Color(0xFF64748B) : const Color(0xFF64748B);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 16,
          color: labelColor.withValues(alpha: 0.7),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.w500,
            color: labelColor,
            letterSpacing: 0.2,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: valueColor,
          ),
        ),
      ],
    );
  }
}