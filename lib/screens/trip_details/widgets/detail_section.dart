import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/shadows.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/models/metric_definition.dart';
import 'package:car_tracker/models/trip_analysis.dart';
import 'package:car_tracker/screens/trip_details/widgets/metric_info.dart';
import 'package:flutter/material.dart';

/// A titled group on the Trip Details page.
///
/// One grouped surface per section rather than a card per metric, so the page
/// reads as a document instead of a wall of floating tiles.
class DetailSection extends StatelessWidget {
  const DetailSection({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.trailing,
    this.padded = true,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  /// Set false when the child paints to its own edges, e.g. the map.
  final bool padded;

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
            padding: const EdgeInsets.only(
              left: AppSpacing.xs,
              bottom: AppSpacing.tight,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          title.toUpperCase(),
                          style: AppTypography.overline.copyWith(
                            color: colors.textTertiary,
                          ),
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          style: AppTypography.bodySmall.copyWith(
                            color: colors.textTertiary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
          ),
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: colors.surfaceBase,
              borderRadius: AppRadii.cardBR,
              border: Border.all(color: colors.border),
              boxShadow: AppShadows.level1,
            ),
            clipBehavior: Clip.antiAlias,
            padding: padded ? const EdgeInsets.all(AppSpacing.md) : null,
            child: child,
          ),
        ],
      ),
    );
  }
}

/// Label/value pair used inside sections. Lays out as a row so long values
/// wrap instead of clipping, and stays legible at large text sizes.
class DetailMetricRow extends StatelessWidget {
  const DetailMetricRow({
    super.key,
    required this.label,
    required this.value,
    this.unit,
    this.source,
    this.valueColor,
    this.metric,
  });

  final String label;
  final String value;
  final String? unit;

  /// When set, a subtle info control appears beside the label.
  final MetricId? metric;

  /// Shown as a small tag when the value is not directly recorded.
  final MetricSource? source;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Semantics(
      // Not excluding descendants, so the info control keeps its own label.
      label: '$label: $value${unit != null ? ' $unit' : ''}',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.tight),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      label,
                      style: AppTypography.bodyMedium.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  if (metric != null) MetricInfoButton(metric: metric!),
                  if (source != null && source != MetricSource.recorded) ...[
                    const SizedBox(width: AppSpacing.tight),
                    MetricSourceTag(source: source!),
                  ],
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.buttonCardGap),
            // Flexible so a long value — coordinates at a large text size —
            // wraps rather than running off the row.
            Flexible(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: value,
                      style: AppTypography.monoMedium.copyWith(
                        color: valueColor ?? colors.textPrimary,
                      ),
                    ),
                    if (unit != null)
                      TextSpan(
                        text: ' $unit',
                        style: AppTypography.labelSmall.copyWith(
                          color: colors.textTertiary,
                        ),
                      ),
                  ],
                ),
                textAlign: TextAlign.right,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Marks a value as calculated or estimated so it is never read as measured.
class MetricSourceTag extends StatelessWidget {
  const MetricSourceTag({super.key, required this.source});

  final MetricSource source;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    final (label, color) = switch (source) {
      MetricSource.recorded => ('RECORDED', colors.textTertiary),
      MetricSource.calculated => ('CALC', colors.textTertiary),
      MetricSource.estimated => ('EST', colors.warning),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: AppRadii.xsBR,
      ),
      child: Text(
        label,
        style: AppTypography.labelSmall.copyWith(color: color, fontSize: 9),
      ),
    );
  }
}

/// Hairline between metric rows.
class DetailDivider extends StatelessWidget {
  const DetailDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Divider(height: 1, thickness: 1, color: AppColors.of(context).border);
  }
}

/// Shown in place of a section body when the data cannot support it.
class DetailUnavailable extends StatelessWidget {
  const DetailUnavailable({
    super.key,
    required this.message,
    this.icon = Icons.info_outline_rounded,
  });

  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Row(
      children: [
        Icon(icon, size: AppSpacing.iconSm, color: colors.textTertiary),
        const SizedBox(width: AppSpacing.tight),
        Expanded(
          child: Text(
            message,
            style: AppTypography.bodySmall.copyWith(
              color: colors.textTertiary,
            ),
          ),
        ),
      ],
    );
  }
}

/// Segmented control used by the map and chart sections.
class DetailSegmentedControl<T> extends StatelessWidget {
  const DetailSegmentedControl({
    super.key,
    required this.values,
    required this.labels,
    required this.selected,
    required this.onChanged,
  });

  final List<T> values;
  final List<String> labels;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: colors.surfaceHover,
        borderRadius: AppRadii.smBR,
        border: Border.all(color: colors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < values.length; i++)
            _Segment(
              label: labels[i],
              isSelected: values[i] == selected,
              onTap: () => onChanged(values[i]),
            ),
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Semantics(
      button: true,
      selected: isSelected,
      inMutuallyExclusiveGroup: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: AppRadii.xsBR,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 30),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.buttonCardGap,
            ),
            decoration: BoxDecoration(
              color: isSelected ? colors.surfaceBase : Colors.transparent,
              borderRadius: AppRadii.xsBR,
              boxShadow: isSelected ? AppShadows.level1 : null,
            ),
            child: Text(
              label,
              style: AppTypography.labelSmall.copyWith(
                color: isSelected ? colors.textPrimary : colors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
