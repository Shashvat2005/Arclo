import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:flutter/material.dart';

typedef RecordingDetails = ({
  String? gpsStatus,
  DateTime? lastFixAt,
  DateTime? lastSavedAt,
});

/// Live measurements and recording controls above the tab bar.
///
/// The surface, tap-to-expand interaction and chevron live in
/// [ExpandableStatsCard]; this widget only supplies Home's live metrics.
class HomeBottomCard extends StatelessWidget {
  const HomeBottomCard({
    super.key,
    required this.isDark,
    required this.status,
    required this.gpsAccuracy,
    required this.altitude,
    required this.coordinates,
    required this.currentSpeed,
    required this.tripDuration,
    required this.tripDistance,
    required this.bearing,
    this.recordingDetails,
    this.footer,
  });

  final bool isDark;
  final String status;
  final String gpsAccuracy;
  final String altitude;
  final String coordinates;
  final double currentSpeed;
  final Duration tripDuration;
  final double tripDistance;
  final double bearing;
  final RecordingDetails? recordingDetails;
  final Widget? footer;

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
      footer: footer,
      compact: _CompactStatsRow(
        isDark: isDark,
        currentSpeed: currentSpeed,
        status: status,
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
        recordingDetails: recordingDetails,
      ),
    );
  }
}

class _CompactStatsRow extends StatelessWidget {
  const _CompactStatsRow({
    required this.isDark,
    required this.currentSpeed,
    required this.status,
    required this.tripDuration,
    required this.tripDistance,
    required this.bearing,
    required this.formatDuration,
  });

  final bool isDark;
  final double currentSpeed;
  final String status;
  final Duration tripDuration;
  final double tripDistance;
  final double bearing;
  final String Function(Duration) formatDuration;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: _MetricGrid(
        children: [
          StatsCardItem(
            label: 'Speed',
            value: '${(currentSpeed * 3.6).toStringAsFixed(1)} km/h',
            isDark: isDark,
            icon: Icons.speed_rounded,
          ),
          StatsCardItem(
            label: 'Status',
            value: status,
            isDark: isDark,
            isStatus: true,
            icon: Icons.circle_rounded,
          ),
          StatsCardItem(
            label: 'Duration',
            value: formatDuration(tripDuration),
            isDark: isDark,
            icon: Icons.timer_rounded,
          ),
          StatsCardItem(
            label: 'Distance',
            value: '${(tripDistance / 1000).toStringAsFixed(1)} km',
            isDark: isDark,
            icon: Icons.straighten_rounded,
          ),
          StatsCardItem(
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

class _ExpandedStatsSection extends StatelessWidget {
  const _ExpandedStatsSection({
    required this.isDark,
    required this.gpsAccuracy,
    required this.altitude,
    required this.coordinates,
    required this.recordingDetails,
  });

  final bool isDark;
  final String gpsAccuracy;
  final String altitude;
  final String coordinates;
  final RecordingDetails? recordingDetails;

  String _formatTime(BuildContext context, DateTime? at, String empty) {
    if (at == null) return empty;
    final local = at.toLocal();
    final time = [
      local.hour,
      local.minute,
      local.second,
    ].map((value) => value.toString().padLeft(2, '0')).join(':');
    if (DateUtils.isSameDay(local, DateTime.now())) return time;
    return '${MaterialLocalizations.of(context).formatShortDate(local)} $time';
  }

  @override
  Widget build(BuildContext context) {
    final details = recordingDetails;
    final border =
        MapControlPalette.maybeOf(context)?.border ??
        AppColors.of(context).borderStrong;
    return Padding(
      // Bottom padding is lighter than the sides because the chevron sits below.
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        children: [
          Divider(height: 1, color: border),
          const SizedBox(height: 12),
          _MetricGrid(
            minimumCellWidth: 96,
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
          if (details != null) ...[
            const SizedBox(height: AppSpacing.sm),
            _MetricGrid(
              minimumCellWidth: 112,
              children: [
                if (details.gpsStatus case final status?)
                  StatsCardItem(
                    isSecondary: true,
                    label: 'GPS status',
                    value: status,
                    isDark: isDark,
                    icon: Icons.gps_fixed_rounded,
                  ),
                StatsCardItem(
                  isSecondary: true,
                  label: 'Last GPS fix',
                  value: _formatTime(context, details.lastFixAt, 'Waiting'),
                  isDark: isDark,
                  icon: Icons.gps_fixed_rounded,
                ),
                StatsCardItem(
                  isSecondary: true,
                  label: 'Last route save',
                  value: _formatTime(
                    context,
                    details.lastSavedAt,
                    'None this session',
                  ),
                  isDark: isDark,
                  icon: Icons.save_outlined,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _MetricGrid extends StatelessWidget {
  const _MetricGrid({required this.children, this.minimumCellWidth = 60});

  final List<Widget> children;
  final double minimumCellWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, bounds) {
        final textScale = MediaQuery.textScalerOf(context).scale(12) / 12;
        final columns = (bounds.maxWidth / (minimumCellWidth * textScale))
            .floor()
            .clamp(1, children.length);
        final width = (bounds.maxWidth / columns).floorToDouble();
        return Wrap(
          runSpacing: AppSpacing.sm,
          children: [
            for (final child in children) SizedBox(width: width, child: child),
          ],
        );
      },
    );
  }
}
