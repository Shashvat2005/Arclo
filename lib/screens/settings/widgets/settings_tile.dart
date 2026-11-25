import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:flutter/material.dart';

/// A single row inside a [SettingsSection].
///
/// Rows share one horizontal inset and a minimum height so the group reads as
/// an even list, but they grow when text scaling makes the labels taller.
class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.titleColor,
    this.iconColor,
    this.trailing,
    this.onTap,
    this.semanticValue,
  });

  /// Minimum row height, comfortably above the 44pt touch target.
  static const double minHeight = 60;

  final IconData icon;
  final String title;
  final String subtitle;
  final Color? titleColor;
  final Color? iconColor;
  final Widget? trailing;
  final VoidCallback? onTap;
  final String? semanticValue;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final accent = iconColor ?? colors.brand;
    final showChevron = trailing == null && onTap != null;

    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: minHeight),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.buttonCardGap,
        ),
        child: Row(
          children: [
            _TileIcon(icon: icon, accent: accent),
            const SizedBox(width: AppSpacing.buttonCardGap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: AppTypography.labelLarge.copyWith(
                      color: titleColor ?? colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: AppTypography.bodySmall.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: AppSpacing.buttonCardGap),
              trailing!,
            ],
            if (showChevron)
              Padding(
                padding: const EdgeInsets.only(left: AppSpacing.tight),
                child: Icon(
                  Icons.chevron_right_rounded,
                  color: colors.textTertiary,
                  size: AppSpacing.iconMd,
                ),
              ),
          ],
        ),
      ),
    );

    if (onTap == null) {
      return content;
    }

    return Semantics(
      button: true,
      label: '$title. $subtitle',
      value: semanticValue,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadii.lgBR,
          child: content,
        ),
      ),
    );
  }
}

/// Rounded tinted square holding the row's leading glyph.
class _TileIcon extends StatelessWidget {
  const _TileIcon({required this.icon, required this.accent});

  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      width: AppSpacing.avatarMd,
      height: AppSpacing.avatarMd,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDark ? 0.16 : 0.09),
        borderRadius: AppRadii.mdBR,
      ),
      child: Center(
        child: Icon(icon, size: AppSpacing.iconSm + 2, color: accent),
      ),
    );
  }
}
