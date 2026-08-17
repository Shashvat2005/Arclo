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

/// Why the trip list has nothing to show.
///
/// Kept as distinct cases because the recovery differs: an empty library needs
/// a first recording, an over-narrow search needs the query cleared, and an
/// empty Favorites tab needs neither — there is nothing to fix, so it says so
/// and offers nothing.
enum EmptyStateKind {
  /// Nothing recorded yet, anywhere.
  noTrips,

  /// The search query matched nothing.
  noSearchResults,

  /// The filters matched nothing.
  noFilterResults,

  /// Favorites is empty.
  noFavorites,
}

/// Shown when the trip list has nothing to display.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    this.kind = EmptyStateKind.noTrips,
    this.query,
    this.onClearSearch,
    this.onClearFilters,
  });

  final EmptyStateKind kind;

  /// The search text, quoted back so the user can see what was searched for.
  final String? query;

  final VoidCallback? onClearSearch;
  final VoidCallback? onClearFilters;

  void _startRecording(BuildContext context) {
    // Switch the shell to the Home tab. Pushing HomeScreen as a route here
    // would replace the navigation shell and strip the nav bar.
    MainNavigationScope.maybeOf(context)?.goTo(NavigationPage.home);
  }

  String get _title => switch (kind) {
    EmptyStateKind.noTrips => 'No Trips Yet',
    EmptyStateKind.noSearchResults => 'No Matching Trips',
    EmptyStateKind.noFilterResults => 'No Trips Match These Filters',
    EmptyStateKind.noFavorites => 'No Favorite Trips',
  };

  String get _message => switch (kind) {
    EmptyStateKind.noTrips =>
      'Start recording your first drive to begin building your journey.',
    EmptyStateKind.noSearchResults => query == null || query!.isEmpty
        ? 'Nothing matched that search.'
        : 'Nothing matched “$query”. Try a trip name or a vehicle.',
    EmptyStateKind.noFilterResults =>
      'No trips match the current filters. Try widening the date range or '
          'clearing them.',
    EmptyStateKind.noFavorites =>
      'Tap the star on a trip to keep it here for quick access.',
  };

  IconData get _icon => switch (kind) {
    EmptyStateKind.noTrips => Icons.directions_car_outlined,
    EmptyStateKind.noSearchResults => Icons.search_off_rounded,
    EmptyStateKind.noFilterResults => Icons.filter_list_off_rounded,
    EmptyStateKind.noFavorites => Icons.star_outline_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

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
                _icon,
                size: AppSpacing.iconXxl,
                color: colors.brand,
              ),
            ),
            const SizedBox(height: AppSpacing.relaxed),
            Semantics(
              header: true,
              child: Text(
                _title,
                style: AppTypography.headlineLarge.copyWith(
                  color: colors.textPrimary,
                ),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: AppSpacing.tight),
            Text(
              _message,
              style: AppTypography.bodyMedium.copyWith(
                color: colors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.section),
            ..._actions(),
          ],
        ),
      ),
    );
  }

  List<Widget> _actions() {
    return switch (kind) {
      EmptyStateKind.noTrips => [
        Builder(
          builder: (context) => SpringButton(
            onPressed: () => _startRecording(context),
            label: 'Start Recording',
            leadingIcon: const Icon(Icons.fiber_manual_record_rounded),
            semanticLabel: 'Start recording a drive on the Home tab',
            hapticType: HapticType.mediumImpact,
          ),
        ),
      ],
      EmptyStateKind.noSearchResults => [
        if (onClearSearch != null)
          SpringButton(
            onPressed: onClearSearch,
            label: 'Clear Search',
            variant: SpringButtonVariant.secondary,
            leadingIcon: const Icon(Icons.close_rounded),
            hapticType: HapticType.lightImpact,
          ),
      ],
      EmptyStateKind.noFilterResults => [
        if (onClearFilters != null)
          SpringButton(
            onPressed: onClearFilters,
            label: 'Clear Filters',
            variant: SpringButtonVariant.secondary,
            leadingIcon: const Icon(Icons.clear_all_rounded),
            hapticType: HapticType.lightImpact,
          ),
      ],
      // Nothing to clear and nothing broken: favouriting a trip is done on the
      // trip, so an action button here would only lead somewhere unhelpful.
      EmptyStateKind.noFavorites => const [],
    };
  }
}
