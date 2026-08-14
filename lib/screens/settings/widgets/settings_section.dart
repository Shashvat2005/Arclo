import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/shadows.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:flutter/material.dart';

/// A titled group of settings rows rendered as one inset card.
///
/// Deliberately an opaque grouped surface rather than a translucent one:
/// Settings is a plain scrolling list with nothing behind it to reveal, so
/// glass would add noise without adding depth.
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.md,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: AppSpacing.xs),
            child: Semantics(
              header: true,
              child: Text(
                title.toUpperCase(),
                style: AppTypography.overline.copyWith(
                  color: colors.textTertiary,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.tight),
          Container(
            decoration: BoxDecoration(
              color: colors.surfaceBase,
              borderRadius: AppRadii.cardBR,
              border: Border.all(color: colors.border, width: 1),
              boxShadow: AppShadows.level1,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(children: _withDividers(colors)),
          ),
        ],
      ),
    );
  }

  /// Hairline between rows, inset past the leading icon so the rule starts at
  /// the text column the way grouped iOS lists do.
  List<Widget> _withDividers(AppColorsData colors) {
    if (children.isEmpty) return const [];

    final result = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      result.add(children[i]);
      if (i < children.length - 1) {
        result.add(
          Divider(
            height: 1,
            thickness: 1,
            indent: AppSpacing.md + AppSpacing.avatarMd + AppSpacing.buttonCardGap,
            endIndent: AppSpacing.md,
            color: colors.border,
          ),
        );
      }
    }
    return result;
  }
}
