import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/utils/finite_value.dart';
import 'package:flutter/material.dart';

/// Point counts and the latest fix, shown under the tracking map.
class TrackingStats extends StatelessWidget {
  const TrackingStats({
    super.key,
    required this.rawPointsCount,
    required this.filteredPointsCount,
    this.currentPoint,
  });

  final int rawPointsCount;
  final int filteredPointsCount;

  /// Was `dynamic`, which let non-finite GPS values reach layout unchecked.
  final LocationPoint? currentPoint;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final point = currentPoint;

    // GPS can report NaN/infinity; clamp before anything reaches the text layer.
    final speedKmh = FiniteValue.doubleValue(point?.speed, min: 0) * 3.6;
    final accuracy = FiniteValue.doubleValue(point?.accuracy, min: 0);
    final altitude = FiniteValue.doubleValue(point?.altitude);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.buttonCardGap,
      ),
      color: colors.surfaceBase,
      child: Row(
        children: [
          Expanded(
            child: LiveStat(
              value: '$rawPointsCount',
              label: 'Raw',
              variant: LiveStatVariant.compact,
            ),
          ),
          Expanded(
            child: LiveStat(
              value: '$filteredPointsCount',
              label: 'Filtered',
              variant: LiveStatVariant.compact,
            ),
          ),
          Expanded(
            child: LiveStat(
              value: point == null ? '--' : speedKmh.toStringAsFixed(1),
              unit: 'km/h',
              label: 'Speed',
              variant: LiveStatVariant.compact,
              isHighlight: true,
            ),
          ),
          Expanded(
            child: LiveStat(
              value: point == null ? '--' : accuracy.toStringAsFixed(1),
              unit: 'm',
              label: 'Accuracy',
              variant: LiveStatVariant.compact,
            ),
          ),
          Expanded(
            child: LiveStat(
              value: point == null ? '--' : altitude.toStringAsFixed(1),
              unit: 'm',
              label: 'Altitude',
              variant: LiveStatVariant.compact,
            ),
          ),
        ],
      ),
    );
  }
}
