import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/models/trip_analysis.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_detail_format.dart';
import 'package:flutter/material.dart';

/// Completed-trip statistics in the Home stats-card idiom.
///
/// Shares [ExpandableStatsCard] with Home, so the surface, tap-to-expand
/// behaviour and chevron are identical. Values come from the already-computed
/// [TripAnalysis]; nothing is calculated here.
class TripStatsCard extends StatelessWidget {
  const TripStatsCard({
    super.key,
    required this.analysis,
    required this.isDark,
  });

  final TripAnalysis analysis;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return ExpandableStatsCard(
      isDark: isDark,
      semanticLabel: 'Trip statistics',
      compact: _CompactRow(analysis: analysis, isDark: isDark),
      expanded: _ExpandedSection(analysis: analysis, isDark: isDark),
    );
  }
}

/// The three headline numbers, plus top speed.
class _CompactRow extends StatelessWidget {
  const _CompactRow({required this.analysis, required this.isDark});

  final TripAnalysis analysis;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          Expanded(
            child: StatsCardItem(
              label: 'Distance',
              value:
                  '${TripDetailFormat.distanceValue(analysis.totalDistance)} km',
              isDark: isDark,
              icon: Icons.straighten_rounded,
            ),
          ),
          Expanded(
            child: StatsCardItem(
              label: 'Avg speed',
              value:
                  '${TripDetailFormat.speedValue(analysis.speed.average)} km/h',
              isDark: isDark,
              icon: Icons.speed_rounded,
            ),
          ),
          Expanded(
            child: StatsCardItem(
              label: 'Duration',
              value: TripDetailFormat.clock(analysis.totalDuration),
              isDark: isDark,
              icon: Icons.timer_rounded,
            ),
          ),
          Expanded(
            child: StatsCardItem(
              label: 'Max speed',
              value: '${TripDetailFormat.speedValue(analysis.speed.max)} km/h',
              isDark: isDark,
              icon: Icons.bolt_rounded,
            ),
          ),
        ],
      ),
    );
  }
}

/// Movement and elevation detail, revealed on tap.
class _ExpandedSection extends StatelessWidget {
  const _ExpandedSection({required this.analysis, required this.isDark});

  final TripAnalysis analysis;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final elevation = analysis.elevation;
    final reliable = elevation.isReliable;

    return Padding(
      // Bottom padding is lighter than the sides because the chevron sits below.
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        children: [
          Divider(height: 1, color: AppColors.of(context).borderStrong),
          const SizedBox(height: 12),
          _Row(
            children: [
              StatsCardItem(
                isSecondary: true,
                label: 'Moving',
                value: TripDetailFormat.clock(analysis.movingDuration),
                isDark: isDark,
                icon: Icons.play_arrow_rounded,
              ),
              StatsCardItem(
                isSecondary: true,
                label: 'Stopped',
                value: TripDetailFormat.clock(analysis.stoppedDuration),
                isDark: isDark,
                icon: Icons.pause_rounded,
              ),
              StatsCardItem(
                isSecondary: true,
                label: 'Stops',
                value: TripDetailFormat.count(analysis.stops.count),
                isDark: isDark,
                icon: Icons.local_parking_rounded,
              ),
            ],
          ),
          const SizedBox(height: 12),
          _Row(
            children: [
              StatsCardItem(
                isSecondary: true,
                label: 'Avg moving',
                value:
                    '${TripDetailFormat.speedValue(analysis.speed.movingAverage)} km/h',
                isDark: isDark,
                icon: Icons.trending_flat_rounded,
              ),
              StatsCardItem(
                isSecondary: true,
                label: 'Max elev',
                value: reliable
                    ? '${TripDetailFormat.metres(elevation.max)} m'
                    : TripDetailFormat.unavailable,
                isDark: isDark,
                icon: Icons.terrain_rounded,
              ),
              StatsCardItem(
                isSecondary: true,
                label: 'Min elev',
                value: reliable
                    ? '${TripDetailFormat.metres(elevation.min)} m'
                    : TripDetailFormat.unavailable,
                isDark: isDark,
                icon: Icons.water_rounded,
              ),
            ],
          ),
          const SizedBox(height: 12),
          _Row(
            children: [
              StatsCardItem(
                isSecondary: true,
                label: 'Ascent',
                value: reliable
                    ? '${TripDetailFormat.metres(elevation.ascent)} m'
                    : TripDetailFormat.unavailable,
                isDark: isDark,
                icon: Icons.north_east_rounded,
              ),
              StatsCardItem(
                isSecondary: true,
                label: 'Descent',
                value: reliable
                    ? '${TripDetailFormat.metres(elevation.descent)} m'
                    : TripDetailFormat.unavailable,
                isDark: isDark,
                icon: Icons.south_east_rounded,
              ),
              StatsCardItem(
                isSecondary: true,
                label: 'Net elev',
                value: reliable
                    ? '${TripDetailFormat.signedMetres(elevation.net)} m'
                    : TripDetailFormat.unavailable,
                isDark: isDark,
                icon: Icons.height_rounded,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Equal-width columns so labels stay aligned across rows and cannot overflow
/// on a narrow device.
class _Row extends StatelessWidget {
  const _Row({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final child in children) Expanded(child: child)],
    );
  }
}
