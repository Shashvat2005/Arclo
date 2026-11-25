// lib/screens/trip_history/widgets/month_header.dart

import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:flutter/material.dart';

/// Section divider for grouping trips by month.
///
/// Mounted by Trip History whenever the list is in chronological order. Under
/// a distance or duration sort the list is flat instead, because month
/// headings over a distance-ordered list would claim an order it does not
/// have.
class MonthHeader extends StatelessWidget {
  final String month;

  const MonthHeader({super.key, required this.month});

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            month,
            style: AppTypography.headlineMedium.copyWith(
              color: colors.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        ExcludeSemantics(
          child: Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.brand,
                  shape: BoxShape.circle,
                ),
                child: const SizedBox.square(dimension: 7),
              ),
              Expanded(
                child: Divider(
                  thickness: 1,
                  color: colors.borderStrong,
                  height: 1,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.tight),
      ],
    );
  }
}
