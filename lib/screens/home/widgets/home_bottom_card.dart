import 'dart:ui';

import 'package:flutter/material.dart';
import 'record_button.dart';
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

  @override
  State<HomeBottomCard> createState() => _HomeBottomCardState();
}

class _HomeBottomCardState extends State<HomeBottomCard> {
  bool _showDetails = false;

  @override
  Widget build(BuildContext context) {
    final statusColor = widget.isPaused
        ? const Color(0xFFF59E0B)
        : Colors.green;
    final glassBase = widget.isDark
        ? const Color(0xFF172033).withValues(alpha: 0.52)
        : const Color(0xFFEAF4FF).withValues(alpha: 0.22);

    final speedKmh = (widget.currentSpeed * 3.6).toStringAsFixed(1);
    final durationStr = _formatDuration(widget.tripDuration);
    final distanceKm = (widget.tripDistance / 1000).toStringAsFixed(1);

    return Semantics(
      button: true,
      label: _showDetails ? 'Hide trip details' : 'Show trip details',
      child: GestureDetector(
        onTap: () => setState(() => _showDetails = !_showDetails),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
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
                borderRadius: BorderRadius.circular(24),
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
                  // Main stats row
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _InfoItem(
                        label: 'Speed',
                        value: '$speedKmh km/h',
                        isDark: widget.isDark,
                      ),
                      _InfoItem(
                        label: 'Status',
                        value: widget.status,
                        isDark: widget.isDark,
                        isStatus: true,
                        statusColor: statusColor,
                      ),
                      _InfoItem(
                        label: 'Duration',
                        value: durationStr,
                        isDark: widget.isDark,
                      ),
                      _InfoItem(
                        label: 'Distance',
                        value: '$distanceKm km',
                        isDark: widget.isDark,
                      ),
                      _InfoItem(
                        label: 'Bearing',
                        value: widget.coordinates != 'Waiting' ? _getBearing(widget.coordinates) : 'N',
                        isDark: widget.isDark,
                      ),
                    ],
                  ),
                  // Expandable details
                  AnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    child: _showDetails
                        ? Padding(
                            padding: const EdgeInsets.only(top: 12),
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
                                    _InfoItem(
                                      label: 'Accuracy',
                                      value: widget.gpsAccuracy,
                                      isDark: widget.isDark,
                                    ),
                                    _InfoItem(
                                      label: 'Elevation',
                                      value: widget.altitude,
                                      isDark: widget.isDark,
                                    ),
                                    _InfoItem(
                                      label: 'Coordinates',
                                      value: widget.coordinates,
                                      isDark: widget.isDark,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  // Action buttons (move with card)
                  const SizedBox(height: 12),
                  _buildActionButtons(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionButtons() {
    if (!widget.isTracking && !widget.isStarting) {
      return TrackingActionButton(
        label: "Start drive tracking",
        icon: Icons.play_arrow,
        color: const Color(0xFF2563EB).withAlpha(200),
        onTap: widget.onStartTracking,
      );
    }

    if (widget.isTracking) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (!widget.isStarting)
            TrackingActionButton(
              label: widget.isPaused
                  ? 'Resume drive tracking'
                  : 'Pause drive tracking',
              icon: widget.isPaused ? Icons.play_arrow : Icons.pause,
              color: const Color(0xFFF59E0B),
              onTap: widget.onPauseResumeTracking,
            ),
          if (!widget.isStarting) const SizedBox(width: 46),
          TrackingActionButton(
            label: 'Stop and save drive tracking',
            icon: Icons.close,
            color: Colors.red,
            onTap: widget.onStopTracking,
          ),
        ],
      );
    }

    return const SizedBox.shrink();
  }

  String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);
    if (hours > 0) {
      return '${hours}h ${minutes.toString().padLeft(2, '0')}m';
    }
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  String _getBearing(String coords) {
    // Simplified - return N for now
    return 'N';
  }
}

class _InfoItem extends StatelessWidget {
  const _InfoItem({
    required this.label,
    required this.value,
    required this.isDark,
    this.isStatus = false,
    this.statusColor = Colors.green,
  });

  final String label;
  final String value;
  final bool isDark;
  final bool isStatus;
  final Color statusColor;

  @override
  Widget build(BuildContext context) {
    final valueStyle = TextStyle(
      fontSize: 10,
      fontWeight: FontWeight.w700,
      color: isStatus
          ? statusColor
          : isDark
              ? Colors.white
              : const Color(0xFF1E293B),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w500,
            color: isDark ? const Color(0xFF64748B) : const Color(0xFF64748B),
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
              Text(value, style: valueStyle),
            ],
          )
        else
          Text(value, style: valueStyle),
      ],
    );
  }
}
