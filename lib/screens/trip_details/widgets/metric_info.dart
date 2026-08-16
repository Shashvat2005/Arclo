import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/metric_definition.dart';
import 'package:car_tracker/models/trip_analysis.dart';
import 'package:car_tracker/screens/trip_details/widgets/detail_section.dart';
import 'package:flutter/material.dart';

/// Small ⓘ shown beside a metric label.
///
/// Deliberately quiet: tertiary tint at label size, so it reads as part of the
/// label rather than a second button competing with the value. The visual glyph
/// is small but the tap target is a full 44pt, achieved with a transparent
/// [SizedBox] rather than padding that would push the label around.
class MetricInfoButton extends StatelessWidget {
  const MetricInfoButton({super.key, required this.metric, this.color});

  final MetricId metric;

  /// Overrides the glyph tint. Used on the gradient hero, where the tertiary
  /// text colour would disappear.
  final Color? color;

  /// Apple's minimum comfortable target.
  static const double hitSize = 44;

  /// The visible glyph.
  static const double glyphSize = 14;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Semantics(
      button: true,
      // Its own node, so a screen reader reaches the control separately from
      // the value it sits beside.
      container: true,
      label: MetricDefinitions.semanticLabel(metric),
      excludeSemantics: true,
      child: Tooltip(
        message: MetricDefinitions.of(metric).title,
        // Transparent Material so the ripple paints over the section surface
        // rather than under it, on the Scaffold's Material.
        child: Material(
          type: MaterialType.transparency,
          child: InkResponse(
            radius: hitSize / 2,
            onTap: () {
              triggerHaptic(HapticType.lightImpact);
              showMetricInfo(context, metric);
            },
            // Centres a 44pt target on the glyph without adding layout bulk
            // beyond the icon's own footprint.
            child: SizedBox(
              width: glyphSize + AppSpacing.tight,
              height: hitSize,
              child: Center(
                child: Icon(
                  Icons.info_outline_rounded,
                  size: glyphSize,
                  color: color ?? colors.textTertiary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The glyph on its own, with no gesture and no reserved target.
///
/// For dense tiles where reserving 44pt beside a one-line label would visibly
/// inflate the layout. Pair it with [MetricInfoTarget], which turns the whole
/// tile into the target instead — a far larger touch area than 44pt, without
/// the extra height.
class MetricInfoGlyph extends StatelessWidget {
  const MetricInfoGlyph({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: AppSpacing.xs),
      child: Icon(
        Icons.info_outline_rounded,
        size: MetricInfoButton.glyphSize,
        color: color ?? AppColors.of(context).textTertiary,
      ),
    );
  }
}

/// Makes an entire statistic tile the info target.
///
/// [readout] is what a screen reader announces for the value itself; the
/// metric's "About …" label is appended so the purpose of the tap is clear.
class MetricInfoTarget extends StatelessWidget {
  const MetricInfoTarget({
    super.key,
    required this.metric,
    required this.readout,
    required this.child,
  });

  final MetricId metric;
  final String readout;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$readout. ${MetricDefinitions.semanticLabel(metric)}',
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkResponse(
          radius: MetricInfoButton.hitSize,
          onTap: () {
            triggerHaptic(HapticType.lightImpact);
            showMetricInfo(context, metric);
          },
          child: child,
        ),
      ),
    );
  }
}

/// Presents a metric's definition without leaving the screen.
///
/// A compact bottom sheet, matching the other explanatory sheets in the app,
/// dismissible by the barrier, a drag, or the Done button.
Future<void> showMetricInfo(BuildContext context, MetricId metric) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    isScrollControlled: true,
    builder: (sheetContext) => _MetricInfoSheet(metric: metric),
  );
}

class _MetricInfoSheet extends StatelessWidget {
  const _MetricInfoSheet({required this.metric});

  final MetricId metric;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final definition = MetricDefinitions.of(metric);

    return TranslucentSurface(
      material: TranslucentMaterial.thick,
      borderRadius: AppRadii.sheetBR,
      child: Container(
        color: colors.surfaceOverlay.withValues(alpha: 0.92),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(
                      top: AppSpacing.buttonCardGap,
                    ),
                    decoration: BoxDecoration(
                      color: colors.borderStrong,
                      borderRadius: BorderRadius.circular(
                        AppRadii.sheetHandle,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.md,
                    AppSpacing.lg,
                    AppSpacing.md,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(
                                definition.title,
                                style: AppTypography.headlineMedium.copyWith(
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                          ),
                          // Provenance stated up front: an estimate should be
                          // recognisable before the text is read.
                          if (definition.source != MetricSource.recorded) ...[
                            const SizedBox(width: AppSpacing.tight),
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: MetricSourceTag(
                                source: definition.source,
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (definition.unit != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          'Measured in ${definition.unit}',
                          style: AppTypography.bodySmall.copyWith(
                            color: colors.textTertiary,
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        definition.description,
                        style: AppTypography.bodyMedium.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                      if (definition.caveat != null) ...[
                        const SizedBox(height: AppSpacing.buttonCardGap),
                        _Caveat(text: definition.caveat!),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      SpringButton(
                        onPressed: () => Navigator.pop(context),
                        label: 'Done',
                        variant: SpringButtonVariant.secondary,
                        fullWidth: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The limits or exclusions worth knowing, set apart from the definition.
class _Caveat extends StatelessWidget {
  const _Caveat({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.buttonCardGap),
      decoration: BoxDecoration(
        color: colors.surfaceHover,
        borderRadius: AppRadii.mdBR,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.lightbulb_outline_rounded,
            size: AppSpacing.iconSm,
            color: colors.textTertiary,
          ),
          const SizedBox(width: AppSpacing.tight),
          Expanded(
            child: Text(
              text,
              style: AppTypography.bodySmall.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
