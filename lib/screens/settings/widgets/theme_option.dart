import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:flutter/material.dart';

/// One segment of the theme picker.
///
/// Icon sits above the label so the segment stays legible at narrow widths and
/// large text sizes, where a horizontal icon+label would clip.
class ThemeOption extends StatelessWidget {
  const ThemeOption({
    super.key,
    required this.mode,
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.isDark,
    required this.onTap,
    this.compact = false,
  });

  final ThemeMode mode;
  final String label;
  final IconData icon;
  final bool isSelected;
  final bool isDark;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    final foreground = isSelected ? colors.textOnBrand : colors.textPrimary;
    final radius = compact ? AppRadii.sm : AppRadii.md;

    return Semantics(
      button: true,
      inMutuallyExclusiveGroup: true,
      selected: isSelected,
      label: '$label theme',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            triggerHaptic(HapticType.selectionClick);
            onTap();
          },
          borderRadius: BorderRadius.circular(radius),
          child: AnimatedContainer(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 200),
            curve: Curves.easeInOut,
            constraints: const BoxConstraints(minHeight: 52),
            padding: EdgeInsets.symmetric(
              horizontal: compact ? AppSpacing.tight : AppSpacing.buttonCardGap,
              vertical: compact ? AppSpacing.tight : AppSpacing.buttonCardGap,
            ),
            decoration: BoxDecoration(
              color: isSelected ? colors.brand : colors.surfaceHover,
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: isSelected ? Colors.transparent : colors.border,
                width: 1,
              ),
              boxShadow: isSelected
                  ? [
                      BoxShadow(
                        color: colors.brand.withValues(alpha: 0.3),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: compact ? AppSpacing.iconSm : AppSpacing.iconSm + 2,
                  color: foreground,
                ),
                const SizedBox(height: AppSpacing.xs + 2),
                Text(
                  label,
                  style: AppTypography.labelSmall.copyWith(color: foreground),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
