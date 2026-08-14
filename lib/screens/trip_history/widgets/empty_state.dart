// lib/screens/trip_history/widgets/empty_state.dart

import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/enums/navigation_page.dart';
import 'package:car_tracker/screens/main_navigation_screen.dart';
import 'package:flutter/material.dart';

/// Shown when the trip list has nothing to display.
///
/// Distinguishes "no trips recorded yet" from "filters matched nothing", since
/// the recovery action is different for each.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, this.isFiltered = false, this.onClearFilters});

  /// Whether the list is empty because of active filters rather than because
  /// no trips exist.
  final bool isFiltered;

  /// Clears the active filters. Required when [isFiltered] is true.
  final VoidCallback? onClearFilters;

  void _startRecording(BuildContext context) {
    // Switch the shell to the Home tab. Pushing HomeScreen as a route here
    // would replace the navigation shell and strip the nav bar.
    MainNavigationScope.maybeOf(context)?.goTo(NavigationPage.home);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    final title = isFiltered ? 'No Matching Trips' : 'No Trips Yet';
    final message = isFiltered
        ? 'No trips match the current filters. Try widening the date range or clearing them.'
        : 'Start recording your first drive to begin building your journey.';

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.section,
          vertical: AppSpacing.relaxed,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: AppSpacing.avatarXl,
              height: AppSpacing.avatarXl,
              decoration: BoxDecoration(
                color: colors.brandSoft,
                borderRadius: AppRadii.cardBR,
              ),
              child: Icon(
                isFiltered
                    ? Icons.filter_list_off_rounded
                    : Icons.directions_car_outlined,
                size: AppSpacing.iconXxl,
                color: colors.brand,
              ),
            ),
            const SizedBox(height: AppSpacing.relaxed),
            Text(
              title,
              style: AppTypography.headlineLarge.copyWith(
                color: colors.textPrimary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.tight),
            Text(
              message,
              style: AppTypography.bodyMedium.copyWith(
                color: colors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.section),
            if (isFiltered)
              SpringButton(
                onPressed: onClearFilters,
                label: 'Clear Filters',
                variant: SpringButtonVariant.secondary,
                leadingIcon: const Icon(Icons.clear_all_rounded),
                hapticType: HapticType.lightImpact,
              )
            else
              SpringButton(
                onPressed: () => _startRecording(context),
                label: 'Start Recording',
                leadingIcon: const Icon(Icons.fiber_manual_record_rounded),
                semanticLabel: 'Start recording a drive on the Home tab',
                hapticType: HapticType.mediumImpact,
              ),
          ],
        ),
      ),
    );
  }
}
