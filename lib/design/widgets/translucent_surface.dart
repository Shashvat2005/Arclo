import 'dart:ui';

import 'package:flutter/material.dart';
import '../tokens/blur.dart' show AppBlur;
import '../tokens/colors.dart';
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
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final solid = AppBlur.reduceTransparencyOf(context);
    final radius = borderRadius ?? AppRadii.sheetBR;
    final weight = switch (material) {
      TranslucentMaterial.thin => AppBlur.thinWeight,
      TranslucentMaterial.regular => AppBlur.regularWeight,
      TranslucentMaterial.thick => AppBlur.thickWeight,
    };
    final wash = isDark ? Colors.white : Colors.black;
    final highlight = showInnerHighlight && !solid;

    final surface = DecoratedBox(
      decoration: BoxDecoration(
        color: solid
            ? colors.surfaceOverlay
            : wash.withValues(alpha: weight.surfaceAlpha),
        borderRadius: radius,
        border: showBorder
            ? Border.all(
                color: solid
                    ? colors.borderStrong
                    : wash.withValues(alpha: weight.borderAlpha),
              )
            : null,
      ),
      child: Padding(
        padding: padding ?? EdgeInsets.zero,
        child: highlight ? _InnerHighlight(child: child) : child,
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: solid ? null : shadows ?? resolvedShadows(isDark),
      ),
      child: ClipRRect(
        borderRadius: radius,
        clipBehavior: clipBehavior,
        child: solid
            ? surface
            : BackdropFilter(
                filter: ImageFilter.blur(
                  sigmaX: weight.blur,
                  sigmaY: weight.blur,
                ),
                child: surface,
              ),
      ),
    );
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
