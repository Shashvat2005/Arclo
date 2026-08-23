import 'package:car_tracker/core/navigation/navigation_state.dart';
import 'package:car_tracker/core/navigation/route_models.dart';
import 'package:car_tracker/core/navigation/route_preferences.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/screens/home/navigation/navigation_format.dart';
import 'package:flutter/material.dart';

/// The routes on offer, before navigation starts.
///
/// Shows what each one costs and how it differs, so choosing between "32 min
/// · 18.4 km" and "35 min · 19.0 km" is a decision rather than a guess.
class RoutePreviewSheet extends StatelessWidget {
  const RoutePreviewSheet({
    super.key,
    required this.session,
    required this.preferences,
    required this.now,
    required this.onSelect,
    required this.onStart,
    required this.onCancel,
  });

  final NavigationSession session;
  final RoutePreferences preferences;
  final DateTime now;

  final ValueChanged<int> onSelect;
  final VoidCallback onStart;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final routes = session.routes;

    return TranslucentSurface(
      material: TranslucentMaterial.thick,
      borderRadius: AppRadii.sheetBR,
      child: Container(
        color: colors.surfaceOverlay.withValues(alpha: 0.94),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.buttonCardGap,
              AppSpacing.lg,
              AppSpacing.md,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.borderStrong,
                      borderRadius: BorderRadius.circular(AppRadii.sheetHandle),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                Semantics(
                  header: true,
                  child: Text(
                    session.destination?.title ?? 'Route',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.headlineMedium.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                if ((session.destination?.subtitle ?? '').isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    session.destination!.subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodySmall.copyWith(
                      color: colors.textTertiary,
                    ),
                  ),
                ],

                const SizedBox(height: AppSpacing.xs),
                Text(
                  preferences.summary,
                  style: AppTypography.labelSmall.copyWith(
                    color: colors.textTertiary,
                  ),
                ),

                const SizedBox(height: AppSpacing.md),

                for (var i = 0; i < routes.length; i++)
                  _RouteOption(
                    route: routes[i],
                    now: now,
                    isSelected: i == session.selectedRouteIndex,
                    onTap: () => onSelect(i),
                  ),

                if (session.failure != null) ...[
                  const SizedBox(height: AppSpacing.buttonCardGap),
                  Text(
                    session.failure!.message,
                    style: AppTypography.bodySmall.copyWith(
                      color: colors.warning,
                    ),
                  ),
                ],

                const SizedBox(height: AppSpacing.md),
                SpringButton(
                  onPressed: routes.isEmpty ? null : onStart,
                  label: 'Start Navigation',
                  fullWidth: true,
                  hapticType: HapticType.mediumImpact,
                ),
                const SizedBox(height: AppSpacing.tight),
                SpringButton(
                  onPressed: onCancel,
                  label: 'Cancel',
                  variant: SpringButtonVariant.secondary,
                  fullWidth: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RouteOption extends StatelessWidget {
  const _RouteOption({
    required this.route,
    required this.now,
    required this.isSelected,
    required this.onTap,
  });

  final RouteAlternative route;
  final DateTime now;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    final duration = NavigationFormat.duration(route.duration);
    final distance = NavigationFormat.distance(route.distance);
    final eta = NavigationFormat.clock(route.summary.arrivalFrom(now));

    return Semantics(
      button: true,
      selected: isSelected,
      inMutuallyExclusiveGroup: true,
      label:
          '${route.label ?? 'Route'}, $duration, $distance, '
          'arriving at $eta',
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadii.mdBR,
          child: Container(
            margin: const EdgeInsets.only(bottom: AppSpacing.tight),
            padding: const EdgeInsets.all(AppSpacing.buttonCardGap),
            constraints: const BoxConstraints(minHeight: 56),
            decoration: BoxDecoration(
              color: isSelected
                  ? colors.brand.withValues(alpha: 0.10)
                  : Colors.transparent,
              borderRadius: AppRadii.mdBR,
              border: Border.all(
                color: isSelected ? colors.brand : colors.border,
                width: isSelected ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Wrapped: at 2.0x "1 h 24 min · 128 km" does not fit
                      // across a narrow phone, and both halves matter.
                      Wrap(
                        spacing: AppSpacing.xs,
                        children: [
                          Text(
                            duration,
                            style: AppTypography.headlineSmall.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                          Text(
                            distance,
                            style: AppTypography.headlineSmall.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${route.label ?? 'Route'} · arrive $eta',
                        maxLines: 2,
                        style: AppTypography.bodySmall.copyWith(
                          color: colors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isSelected)
                  Icon(
                    Icons.check_circle_rounded,
                    size: AppSpacing.iconSm,
                    color: colors.brand,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
