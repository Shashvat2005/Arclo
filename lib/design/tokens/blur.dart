library design.tokens.blur;

/// Centralized blur and translucent material specifications for Car Tracker.
/// Prevents every widget from inventing its own blur radius and opacity.
/// Materials are used selectively for depth hierarchy, not everywhere.

import 'dart:ui';

import 'package:flutter/material.dart';

/// Describes a translucent material weight.
class MaterialWeight {
  final double surfaceAlpha;  // 0.0 to 1.0
  final double blur;          // BackdropFilter sigma
  final double borderAlpha;   // 0.0 to 1.0

  const MaterialWeight({
    required this.surfaceAlpha,
    required this.blur,
    required this.borderAlpha,
  });
}

class AppBlur {
  AppBlur._();

  // ═══════════════════════════════════════════════════════════════
  // BLUR RADII (sigma for BackdropFilter)
  // ══════════════════════════════════════════════════════════════
  static const double none = 0.0;
  static const double thin = 8.0;       // Subtle - chips, badges
  static const double regular = 16.0;   // Standard - cards, float buttons
  static const double thick = 24.0;     // Strong - sheets, nav bar
  static const double heavy = 40.0;     // Modal - full-screen overlays

  // Semantic aliases
  static const double navBar = thick;           // 24 - navigation bar
  static const double floatButton = regular;    // 16 - map float buttons
  static const double bottomSheet = thick;      // 24 - bottom sheets
  static const double modalSheet = heavy;       // 40 - modal overlays
  static const double headerAction = 18.0;      // 18 - header icon buttons
  static const double statCard = 20.0;          // 20 - stat cards over map

  // ═══════════════════════════════════════════════════════════════
  // MATERIAL WEIGHTS (semantic - combines blur + surface opacity)
  // ══════════════════════════════════════════════════════════════
  // Each weight has a surface color (with alpha) and blur radius.
  // Use AppBlur.resolve(context, weight) to get the decoration.

  static const MaterialWeight thinWeight = MaterialWeight(
    surfaceAlpha: 0.10,   // ~10%
    blur: thin,
    borderAlpha: 0.08,    // ~8%
  );

  static const MaterialWeight regularWeight = MaterialWeight(
    surfaceAlpha: 0.15,   // ~15%
    blur: regular,
    borderAlpha: 0.12,    // ~12%
  );

  static const MaterialWeight thickWeight = MaterialWeight(
    surfaceAlpha: 0.25,   // ~25%
    blur: thick,
    borderAlpha: 0.18,    // ~18%
  );

  static const MaterialWeight heavyWeight = MaterialWeight(
    surfaceAlpha: 0.4,    // ~40%
    blur: heavy,
    borderAlpha: 0.25,    // ~25%
  );

  // ══════════════════════════════════════════════════════════════
  // REDUCE TRANSPARENCY VARIANTS
  // When user prefers reduced transparency, materials become more opaque
  // and blur is reduced/removed.
  // ══════════════════════════════════════════════════════════════
  static const MaterialWeight thinWeightReduced = MaterialWeight(
    surfaceAlpha: 0.6,
    blur: 0.0,
    borderAlpha: 0.15,
  );

  static const MaterialWeight regularWeightReduced = MaterialWeight(
    surfaceAlpha: 0.75,
    blur: 0.0,
    borderAlpha: 0.2,
  );

  static const MaterialWeight thickWeightReduced = MaterialWeight(
    surfaceAlpha: 0.85,
    blur: 8.0,
    borderAlpha: 0.25,
  );

  static const MaterialWeight heavyWeightReduced = MaterialWeight(
    surfaceAlpha: 0.95,
    blur: 16.0,
    borderAlpha: 0.3,
  );

  // ══════════════════════════════════════════════════════════════
  // RESOLVE HELPERS
  // ══════════════════════════════════════════════════════════════
  static MaterialWeight resolve(BuildContext context, MaterialWeight weight) {
    final reduceTransparency = _reduceTransparency(context);
    if (reduceTransparency) {
      if (identical(weight, thinWeight)) return thinWeightReduced;
      if (identical(weight, regularWeight)) return regularWeightReduced;
      if (identical(weight, thickWeight)) return thickWeightReduced;
      if (identical(weight, heavyWeight)) return heavyWeightReduced;
    }
    return weight;
  }

  static bool _reduceTransparency(BuildContext context) {
    // Check for high contrast or reduced transparency preference
    // Note: Flutter doesn't have direct prefers-reduced-transparency,
    // but we can check high contrast as a proxy.
    final mediaQuery = MediaQuery.of(context);
    return mediaQuery.highContrast || mediaQuery.disableAnimations;
  }

  /// Build a BoxDecoration for a material weight.
  static BoxDecoration decoration(
    BuildContext context, {
    required MaterialWeight weight,
    BorderRadius? borderRadius,
    List<BoxShadow>? shadows,
  }) {
    final resolved = resolve(context, weight);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Color surfaceColor;
    Color borderColor;

    if (isDark) {
      surfaceColor = Colors.white.withValues(alpha: resolved.surfaceAlpha);
      borderColor = Colors.white.withValues(alpha: resolved.borderAlpha);
    } else {
      surfaceColor = Colors.black.withValues(alpha: resolved.surfaceAlpha);
      borderColor = Colors.black.withValues(alpha: resolved.borderAlpha);
    }

    return BoxDecoration(
      color: surfaceColor,
      borderRadius: borderRadius,
      border: Border.all(color: borderColor, width: 1),
      boxShadow: shadows,
    );
  }
}

/// Extension for easy access in widgets.
extension AppBlurContext on BuildContext {
  BoxDecoration materialDecoration({
    MaterialWeight weight = AppBlur.regularWeight,
    BorderRadius? borderRadius,
    List<BoxShadow>? shadows,
  }) {
    return AppBlur.decoration(this, weight: weight, borderRadius: borderRadius, shadows: shadows);
  }

  BackdropFilter materialFilter({
    MaterialWeight weight = AppBlur.regularWeight,
    required Widget child,
  }) {
    final resolved = AppBlur.resolve(this, weight);
    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: resolved.blur, sigmaY: resolved.blur),
      child: child,
    );
  }

  Widget materialContainer({
    MaterialWeight weight = AppBlur.regularWeight,
    BorderRadius? borderRadius,
    List<BoxShadow>? shadows,
    required Widget child,
  }) {
    final decoration = materialDecoration(weight: weight, borderRadius: borderRadius, shadows: shadows);
    return Container(decoration: decoration, child: child);
  }
}