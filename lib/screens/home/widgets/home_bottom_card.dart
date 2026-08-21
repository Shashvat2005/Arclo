import 'package:car_tracker/design/widgets.dart';
import 'package:flutter/material.dart';

/// Glass stats card anchored above the Home action buttons.
///
/// The surface, tap-to-expand interaction and chevron live in
/// [ExpandableStatsCard]; this widget only supplies Home's live metrics.
class HomeBottomCard extends StatelessWidget {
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
  final double bearing;

  static String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);
    if (hours > 0) {
      return '${hours}h ${minutes.toString().padLeft(2, '0')}m';
    }
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return ExpandableStatsCard(
      isDark: isDark,
      compact: _CompactStatsRow(
        isDark: isDark,
        currentSpeed: currentSpeed,
        status: status,
        isPaused: isPaused,
        tripDuration: tripDuration,
        tripDistance: tripDistance,
        bearing: bearing,
        formatDuration: _formatDuration,
      ),
      expanded: _ExpandedStatsSection(
        isDark: isDark,
        gpsAccuracy: gpsAccuracy,
        altitude: altitude,
        coordinates: coordinates,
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
      // Equal shares rather than five natural widths: the readouts grow with
      // their contents — a speed reaches "120.0 km/h", a bearing "270°" — and
      // five intrinsic columns overflow a narrow phone.
      child: Row(
        children: [
          Expanded(
            child: StatsCardItem(
              label: 'Speed',
              value: '${(currentSpeed * 3.6).toStringAsFixed(1)} km/h',
              isDark: isDark,
              icon: Icons.speed_rounded,
            ),
          ),
          Expanded(
            child: StatsCardItem(
              label: 'Status',
              value: status,
              isDark: isDark,
              isStatus: true,
              statusColor: isPaused ? const Color(0xFFF59E0B) : Colors.green,
              icon: Icons.circle_rounded,
            ),
          ),
          Expanded(
            child: StatsCardItem(
              label: 'Duration',
              value: formatDuration(tripDuration),
              isDark: isDark,
              icon: Icons.timer_rounded,
            ),
          ),
          Expanded(
            child: StatsCardItem(
              label: 'Distance',
              value: '${(tripDistance / 1000).toStringAsFixed(1)} km',
              isDark: isDark,
              icon: Icons.straighten_rounded,
            ),
          ),
          Expanded(
            child: StatsCardItem(
              label: 'Bearing',
              value: bearing != 0 ? '${bearing.toStringAsFixed(0)}°' : 'N',
              isDark: isDark,
              icon: Icons.compass_calibration_rounded,
            ),
          ),
        ],
      ),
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
      // Bottom padding is lighter than the sides because the chevron sits below.
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        children: [
          Divider(height: 1, color: Colors.white.withValues(alpha: 0.22)),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              StatsCardItem(
                isSecondary: true,
                label: 'Accuracy',
                value: gpsAccuracy,
                isDark: isDark,
                icon: Icons.gps_fixed_rounded,
              ),
              StatsCardItem(
                isSecondary: true,
                label: 'Elevation',
                value: altitude,
                isDark: isDark,
                icon: Icons.terrain_rounded,
              ),
              StatsCardItem(
                isSecondary: true,
                label: 'Coordinates',
                value: coordinates,
                isDark: isDark,
                icon: Icons.location_on_rounded,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
