import 'dart:ui';

import 'package:flutter/material.dart';
import '../tokens/blur.dart' show AppBlur, MaterialWeight;
import '../tokens/radii.dart';

/// Predefined material weights for translucent surfaces.
enum TranslucentMaterial {
  /// Thin material (~10% opacity, 8px blur) - for chips, badges, small controls.
  thin,

  /// Regular material (~15% opacity, 16px blur) - for cards, float buttons.
  regular,

  /// Thick material (~25% opacity, 24px blur) - for sheets, nav bars.
  thick,
}

/// A translucent surface with backdrop blur, border, and optional shadow.
/// Respects reduced transparency preference.
class TranslucentSurface extends StatelessWidget {
  const TranslucentSurface({
    super.key,
    required this.child,
    this.material = TranslucentMaterial.regular,
    this.borderRadius,
    this.padding,
    this.shadows,
    this.showBorder = true,
    this.showInnerHighlight = true,
    this.clipBehavior = Clip.antiAlias,
  });

  /// The child widget to display inside the surface.
  final Widget child;

  /// Material weight preset.
  final TranslucentMaterial material;

  /// Custom border radius (defaults to sheet radius).
  final BorderRadius? borderRadius;

  /// Optional internal padding.
  final EdgeInsetsGeometry? padding;

  /// Optional custom shadows.
  final List<BoxShadow>? shadows;

  /// Whether to show the border.
  final bool showBorder;

  /// Whether to show the inner highlight (top edge catch-light).
  final bool showInnerHighlight;

  /// Clip behavior for the container.
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceTransparency = _reduceTransparency(context);

    final (surfaceColor, borderColor, blurSigma, resolvedShadows) =
        _resolveAppearance(context, isDark, reduceTransparency);

    return ClipRRect(
      borderRadius: borderRadius ?? AppRadii.sheetBR,
      clipBehavior: clipBehavior,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surfaceColor,
            borderRadius: borderRadius ?? AppRadii.sheetBR,
            border: showBorder ? Border.all(color: borderColor, width: 1) : null,
            boxShadow: shadows ?? resolvedShadows,
          ),
          child: Padding(
            padding: padding ?? EdgeInsets.zero,
            child: showInnerHighlight
                ? _InnerHighlight(child: child)
                : child,
          ),
        ),
      ),
    );
  }

  (Color, Color, double, List<BoxShadow>) _resolveAppearance(
    BuildContext context,
    bool isDark,
    bool reduceTransparency,
  ) {
    MaterialWeight weight;
    switch (material) {
      case TranslucentMaterial.thin:
        weight = reduceTransparency ? AppBlur.thinWeightReduced : AppBlur.thinWeight;
        break;
      case TranslucentMaterial.regular:
        weight = reduceTransparency ? AppBlur.regularWeightReduced : AppBlur.regularWeight;
        break;
      case TranslucentMaterial.thick:
        weight = reduceTransparency ? AppBlur.thickWeightReduced : AppBlur.thickWeight;
        break;
    }

    final resolved = AppBlur.resolve(context, weight);

    Color surfaceColor;
    Color borderColor;

    if (isDark) {
      surfaceColor = Colors.white.withValues(alpha: resolved.surfaceAlpha);
      borderColor = Colors.white.withValues(alpha: resolved.borderAlpha);
    } else {
      surfaceColor = Colors.black.withValues(alpha: resolved.surfaceAlpha);
      borderColor = Colors.black.withValues(alpha: resolved.borderAlpha);
    }

    return (surfaceColor, borderColor, resolved.blur, resolvedShadows(isDark));
  }

  List<BoxShadow> resolvedShadows(bool isDark) {
    return isDark
        ? [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.3),
              blurRadius: 24,
              offset: const Offset(0, 12),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
          ]
        : [
            BoxShadow(
              color: const Color(0xFF1E3A5F).withValues(alpha: 0.2),
              blurRadius: 28,
              offset: const Offset(0, 14),
            ),
            BoxShadow(
              color: Colors.white.withValues(alpha: 0.24),
              blurRadius: 1,
              offset: const Offset(0, -1),
            ),
          ];
  }

  bool _reduceTransparency(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    return mediaQuery.highContrast || mediaQuery.disableAnimations;
  }
}

/// Internal widget for the inner highlight (top edge catch-light).
class _InnerHighlight extends StatelessWidget {
  const _InnerHighlight({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Stack(
      children: [
        child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: Container(
              height: 1,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: isDark
                      ? [
                          Colors.black.withValues(alpha: 0.1),
                          Colors.transparent,
                        ]
                      : [
                          Colors.white.withValues(alpha: 0.3),
                          Colors.transparent,
                        ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}