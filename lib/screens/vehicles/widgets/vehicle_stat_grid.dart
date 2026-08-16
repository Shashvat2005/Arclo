import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/models/metric_definition.dart';
import 'package:car_tracker/models/trip_analysis.dart';
import 'package:car_tracker/screens/trip_details/widgets/detail_section.dart';
import 'package:car_tracker/screens/trip_details/widgets/metric_info.dart';
import 'package:flutter/material.dart';

/// One value/label pair in a statistics grid.
class VehicleStat {
  const VehicleStat({
    required this.value,
    required this.label,
    this.unit,
    this.source,
    this.metric,
  });

  final String value;
  final String label;
  final String? unit;

  /// When set, a subtle info control appears beside the label.
  final MetricId? metric;

  /// Shown as a small tag when the value is not directly recorded.
  final MetricSource? source;
}

/// A prominent single figure, used for the headline metric of a section.
class VehicleHeroStat extends StatelessWidget {
  const VehicleHeroStat({super.key, required this.stat});

  final VehicleStat stat;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return _StatShell(
      stat: stat,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  stat.value,
                  maxLines: 1,
                  style: AppTypography.displaySmall.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
                if (stat.unit != null) ...[
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    stat.unit!,
                    style: AppTypography.labelMedium.copyWith(
                      color: colors.textTertiary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Flexible(
                child: Text(
                  stat.label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.overline.copyWith(
                    color: colors.textTertiary,
                  ),
                ),
              ),
              if (stat.metric != null) const MetricInfoGlyph(),
              if (stat.source != null &&
                  stat.source != MetricSource.recorded) ...[
                const SizedBox(width: AppSpacing.tight),
                MetricSourceTag(source: stat.source!),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Two-column grid of supporting statistics.
///
/// Collapses to a single column above a large text scale so nothing is
/// squeezed, rather than shrinking the numbers.
class VehicleStatGrid extends StatelessWidget {
  const VehicleStatGrid({super.key, required this.stats});

  final List<VehicleStat> stats;

  @override
  Widget build(BuildContext context) {
    final columns = MediaQuery.textScalerOf(context).scale(1) > 1.5 ? 1 : 2;

    final rows = <List<VehicleStat>>[];
    for (var i = 0; i < stats.length; i += columns) {
      rows.add(stats.sublist(i, (i + columns).clamp(0, stats.length)));
    }

    return Column(
      children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: AppSpacing.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var c = 0; c < columns; c++) ...[
                if (c > 0) const SizedBox(width: AppSpacing.buttonCardGap),
                Expanded(
                  child: c < rows[r].length
                      ? _CompactStat(stat: rows[r][c])
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class _CompactStat extends StatelessWidget {
  const _CompactStat({required this.stat});

  final VehicleStat stat;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return _StatShell(
      stat: stat,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  stat.value,
                  maxLines: 1,
                  style: AppTypography.headlineMedium.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
                if (stat.unit != null) ...[
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    stat.unit!,
                    style: AppTypography.labelSmall.copyWith(
                      color: colors.textTertiary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Flexible(
                child: Text(
                  stat.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodySmall.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ),
              if (stat.metric != null) const MetricInfoGlyph(),
              if (stat.source != null &&
                  stat.source != MetricSource.recorded) ...[
                const SizedBox(width: AppSpacing.xs),
                MetricSourceTag(source: stat.source!),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Announces the statistic, and makes the whole tile the info target when the
/// statistic has a definition.
class _StatShell extends StatelessWidget {
  const _StatShell({required this.stat, required this.child});

  final VehicleStat stat;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final readout =
        '${stat.label}: ${stat.value}${stat.unit != null ? ' ${stat.unit}' : ''}';

    if (stat.metric == null) {
      return Semantics(label: readout, excludeSemantics: true, child: child);
    }

    return MetricInfoTarget(
      metric: stat.metric!,
      readout: readout,
      child: child,
    );
  }
}
