import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:flutter/material.dart';

/// Rolling diagnostic log for the tracking harness.
class TrackingLogs extends StatelessWidget {
  const TrackingLogs({super.key, required this.logs});

  final List<String> logs;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Container(
      height: 120,
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.tight),
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: AppRadii.mdBR,
        border: Border.all(color: colors.border),
      ),
      child: Semantics(
        label: 'Tracking log',
        child: ListView.builder(
          reverse: true,
          itemCount: logs.length,
          itemBuilder: (context, index) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Text(
                logs[index],
                style: AppTypography.monoSmall.copyWith(
                  color: colors.success,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
