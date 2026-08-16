import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/models/metric_definition.dart';
import 'package:car_tracker/models/trip_analysis.dart';
import 'package:car_tracker/screens/trip_details/widgets/metric_info.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_detail_format.dart';
import 'package:flutter/material.dart';

/// The headline summary of a trip.
///
/// Distance is the single hero number; the five supporting speed and duration
/// figures sit beneath it in a quiet grid. Only this block is gradient-filled —
/// everything further down the page uses neutral grouped surfaces, so the eye
/// lands here first.
class TripDetailHero extends StatelessWidget {
  const TripDetailHero({super.key, required this.analysis});

  final TripAnalysis analysis;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);

    final onGradient = colors.textOnBrand;
    final muted = onGradient.withValues(alpha: isDark ? 0.80 : 0.90);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        borderRadius: AppRadii.xxxlBR,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [colors.brandSoft, colors.brandPressed]
              : [colors.brand, colors.brandPressed],
        ),
        boxShadow: [
          BoxShadow(
            color: colors.brand.withValues(alpha: isDark ? 0.45 : 0.28),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MetricInfoTarget(
            metric: MetricId.totalDistance,
            readout:
                'Total distance ${TripDetailFormat.distanceValue(analysis.totalDistance)} kilometres',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      'TOTAL DISTANCE',
                      style: AppTypography.overline.copyWith(color: muted),
                    ),
                    MetricInfoGlyph(color: muted),
                  ],
                ),
                const SizedBox(height: AppSpacing.buttonCardGap),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          TripDetailFormat.distanceValue(
                            analysis.totalDistance,
                          ),
                          maxLines: 1,
                          style: AppTypography.displayLarge.copyWith(
                            color: onGradient,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.tight),
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.tight),
                      child: Text(
                        'km',
                        style: AppTypography.headlineSmall.copyWith(
                          color: muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Container(height: 1, color: onGradient.withValues(alpha: 0.20)),
          const SizedBox(height: AppSpacing.md),
          _HeroGrid(
            onGradient: onGradient,
            muted: muted,
            entries: [
              (
                'Total',
                TripDetailFormat.clock(analysis.totalDuration),
                null,
                MetricId.totalDuration,
              ),
              (
                'Moving',
                TripDetailFormat.clock(analysis.movingDuration),
                null,
                MetricId.movingDuration,
              ),
              (
                'Stopped',
                TripDetailFormat.clock(analysis.stoppedDuration),
                null,
                MetricId.stoppedDuration,
              ),
              (
                'Avg speed',
                TripDetailFormat.speedValue(analysis.speed.average),
                'km/h',
                MetricId.averageSpeed,
              ),
              (
                'Avg moving',
                TripDetailFormat.speedValue(analysis.speed.movingAverage),
                'km/h',
                MetricId.averageMovingSpeed,
              ),
              (
                'Max speed',
                TripDetailFormat.speedValue(analysis.speed.max),
                'km/h',
                MetricId.maxSpeed,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Three-across grid that reflows to two columns when text is scaled up.
class _HeroGrid extends StatelessWidget {
  const _HeroGrid({
    required this.entries,
    required this.onGradient,
    required this.muted,
  });

  final List<(String, String, String?, MetricId)> entries;
  final Color onGradient;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final columns = scale > 1.3 ? 2 : 3;

    final rows = <List<(String, String, String?, MetricId)>>[];
    for (var i = 0; i < entries.length; i += columns) {
      rows.add(
        entries.sublist(i, (i + columns).clamp(0, entries.length)),
      );
    }

    return Column(
      children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: AppSpacing.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var c = 0; c < columns; c++)
                Expanded(
                  child: c < rows[r].length
                      ? _HeroStat(
                          label: rows[r][c].$1,
                          value: rows[r][c].$2,
                          unit: rows[r][c].$3,
                          metric: rows[r][c].$4,
                          onGradient: onGradient,
                          muted: muted,
                        )
                      : const SizedBox.shrink(),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({
    required this.label,
    required this.value,
    required this.unit,
    required this.metric,
    required this.onGradient,
    required this.muted,
  });

  final String label;
  final String value;
  final String? unit;
  final MetricId metric;
  final Color onGradient;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return MetricInfoTarget(
      metric: metric,
      readout: '$label: $value${unit != null ? ' $unit' : ''}',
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
                  value,
                  maxLines: 1,
                  style: AppTypography.monoMedium.copyWith(color: onGradient),
                ),
                if (unit != null) ...[
                  const SizedBox(width: 3),
                  Text(
                    unit!,
                    style: AppTypography.labelSmall.copyWith(color: muted),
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
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.labelSmall.copyWith(color: muted),
                ),
              ),
              MetricInfoGlyph(color: muted),
            ],
          ),
        ],
      ),
    );
  }
}
