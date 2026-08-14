// lib/screens/trip_history/widgets/month_header.dart

import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:flutter/material.dart';

/// Section divider for grouping trips by month.
///
/// Not currently mounted by [TripHistoryScreen], which uses a single flat list;
/// kept on the design system so it is ready if month grouping is reintroduced.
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
        Divider(thickness: 1, color: colors.border, height: 1),
        const SizedBox(height: AppSpacing.tight),
      ],
    );
  }
}
