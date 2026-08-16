import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/metric_definition.dart';
import 'package:car_tracker/models/trip_analysis.dart';
import 'package:car_tracker/screens/trip_details/widgets/detail_section.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_detail_format.dart';
import 'package:flutter/material.dart';

/// One stop, as a row in the Stops section.
///
/// Quiet by design: a drive with a dozen stops should read as a list, not a
/// dozen cards competing with the sections around them.
class StopRow extends StatelessWidget {
  const StopRow({
    super.key,
    required this.index,
    required this.stop,
    required this.onTap,
  });

  /// 1-based position in the trip.
  final int index;
  final TripStop stop;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Semantics(
      button: true,
      label:
          'Stop $index, ${TripDetailFormat.spokenDuration(stop.duration)}, '
          'from ${TripDetailFormat.time(stop.start)} '
          'to ${TripDetailFormat.time(stop.end)}',
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: AppRadii.smBR,
          onTap: () {
            triggerHaptic(HapticType.lightImpact);
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.tight),
            child: Row(
              children: [
                _Index(index: index),
                const SizedBox(width: AppSpacing.buttonCardGap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        TripDetailFormat.duration(stop.duration),
                        style: AppTypography.monoMedium.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${TripDetailFormat.time(stop.start)} – '
                        '${TripDetailFormat.time(stop.end)}',
                        style: AppTypography.bodySmall.copyWith(
                          color: colors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: AppSpacing.iconSm,
                  color: colors.textTertiary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Index extends StatelessWidget {
  const _Index({required this.index});

  final int index;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Container(
      width: 26,
      height: 26,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.brand.withValues(alpha: 0.12),
        shape: BoxShape.circle,
      ),
      child: Text(
        '$index',
        style: AppTypography.labelSmall.copyWith(color: colors.brand),
      ),
    );
  }
}

/// Compact detail for one stop.
///
/// A sheet rather than a screen: there is not enough here to justify a push,
/// and the trip stays visible behind it.
Future<void> showStopDetail(
  BuildContext context, {
  required int index,
  required TripStop stop,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    isScrollControlled: true,
    builder: (_) => _StopDetailSheet(index: index, stop: stop),
  );
}

class _StopDetailSheet extends StatelessWidget {
  const _StopDetailSheet({required this.index, required this.stop});

  final int index;
  final TripStop stop;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return TranslucentSurface(
      material: TranslucentMaterial.thick,
      borderRadius: AppRadii.sheetBR,
      child: Container(
        color: colors.surfaceOverlay.withValues(alpha: 0.92),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(
                      top: AppSpacing.buttonCardGap,
                    ),
                    decoration: BoxDecoration(
                      color: colors.borderStrong,
                      borderRadius: BorderRadius.circular(
                        AppRadii.sheetHandle,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.md,
                    AppSpacing.lg,
                    AppSpacing.md,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'Stop $index',
                          style: AppTypography.headlineMedium.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      DetailMetricRow(
                        label: 'Duration',
                        metric: MetricId.stopDuration,
                        value: TripDetailFormat.duration(stop.duration),
                      ),
                      const DetailDivider(),
                      DetailMetricRow(
                        label: 'Started',
                        value: TripDetailFormat.time(stop.start),
                      ),
                      const DetailDivider(),
                      DetailMetricRow(
                        label: 'Ended',
                        value: TripDetailFormat.time(stop.end),
                      ),
                      const DetailDivider(),
                      DetailMetricRow(
                        label: 'Coordinates',
                        value: TripDetailFormat.coordinates(stop.position),
                      ),
                      if (stop.horizontalAccuracy != null) ...[
                        const DetailDivider(),
                        DetailMetricRow(
                          label: 'Accuracy',
                          metric: MetricId.stopAccuracy,
                          value: TripDetailFormat.metres(
                            stop.horizontalAccuracy!,
                            decimals: 1,
                          ),
                          unit: 'm',
                        ),
                      ],
                      if (stop.sampleCount != null) ...[
                        const DetailDivider(),
                        DetailMetricRow(
                          label: 'Fixes observed',
                          value: TripDetailFormat.count(stop.sampleCount!),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      SpringButton(
                        onPressed: () => Navigator.pop(context),
                        label: 'Done',
                        variant: SpringButtonVariant.secondary,
                        fullWidth: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
