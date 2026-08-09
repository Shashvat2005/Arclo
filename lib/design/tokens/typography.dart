library design.tokens.typography;

/// Centralized typography system for Car Tracker.
/// Uses platform/system fonts (San Francisco on iOS, Roboto on Android)
/// with optical sizing: tighter tracking for display, comfortable for body.
/// All text styles respect Flutter's textScaleFactor for accessibility.

import 'package:flutter/material.dart';
import 'colors.dart';

/// Base font family - uses platform default (system-ui).
/// Do NOT hardcode 'SF Pro' or bundle custom fonts.
const String _fontFamily = 'system-ui';

/// Typography scale with semantic roles.
/// Sizes, weights, line heights, and letter spacing are tuned per role.
class AppTypography {
  AppTypography._();

  // ═══════════════════════════════════════════════════════════════
  // DISPLAY / HERO - Large numbers, hero metrics
  // Tight tracking, tight leading, heavy weight
  // ═══════════════════════════════════════════════════════════════
  static const displayLarge = TextStyle(
    fontFamily: _fontFamily,
    fontSize: 56,
    fontWeight: FontWeight.w800,
    height: 1.0,
    letterSpacing: -1.5,
  );

  static const displayMedium = TextStyle(
    fontFamily: _fontFamily,
    fontSize: 36,
    fontWeight: FontWeight.w700,
    height: 1.05,
    letterSpacing: -0.8,
  );

  static const displaySmall = TextStyle(
    fontFamily: _fontFamily,
    fontSize: 28,
    fontWeight: FontWeight.w700,
    height: 1.1,
    letterSpacing: -0.5,
  );

  // ═══════════════════════════════════════════════════════════════
  // HEADLINES - Screen titles, major section headers
  // Moderately tight tracking
  // ══════════════════════════════════════════════════════════════
  static const headlineLarge = TextStyle(
    fontFamily: _fontFamily,
    fontSize: 24,
    fontWeight: FontWeight.w700,
    height: 1.2,
    letterSpacing: -0.3,
  );

  static const headlineMedium = TextStyle(
    fontFamily: _fontFamily,
    fontSize: 20,
    fontWeight: FontWeight.w700,
    height: 1.25,
    letterSpacing: -0.2,
  );

  static const headlineSmall = TextStyle(
    fontFamily: _fontFamily,
    fontSize: 18,
    fontWeight: FontWeight.w600,
    height: 1.3,
    letterSpacing: -0.1,
  );

  // ══════════════════════════════════════════════════════════════
  // BODY - Primary reading text
  // Comfortable tracking, relaxed leading
  // ═════════════════════════════════════════════════════════════
  static const bodyLarge = TextStyle(
    fontFamily: _fontFamily,
    fontSize: 17,
    fontWeight: FontWeight.w400,
    height: 1.45,
    letterSpacing: -0.02,
  );

  static const bodyMedium = TextStyle(
    fontFamily: _fontFamily,
    fontSize: 15,
    fontWeight: FontWeight.w400,
    height: 1.5,
    letterSpacing: 0.0,
  );

  static const bodySmall = TextStyle(
    fontFamily: _fontFamily,
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 1.5,
    letterSpacing: 0.1,
  );

  // ═════════════════════════════════════════════════════════════
  // LABELS - Buttons, chips, form labels, captions
  // Medium weight, slightly wider tracking for legibility at small sizes
  // ════════════════════════════════════════════════════════════
  static const labelLarge = TextStyle(
    fontFamily: _fontFamily,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    height: 1.3,
    letterSpacing: 0.1,
  );

  static const labelMedium = TextStyle(
    fontFamily: _fontFamily,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    height: 1.3,
    letterSpacing: 0.2,
  );

  static const labelSmall = TextStyle(
    fontFamily: _fontFamily,
    fontSize: 11,
    fontWeight: FontWeight.w600,
    height: 1.3,
    letterSpacing: 0.5,
  );

  // ═══════════════════════════════════════════════════════════
  // MONOSPACE - Live statistics, timers, numeric readouts
  // Tabular figures for stable width during animation
  // ══════════════════════════════════════════════════════════
  static const monoLarge = TextStyle(
    fontFamily: 'monospace',
    fontSize: 24,
    fontWeight: FontWeight.w800,
    height: 1.0,
    letterSpacing: 1.0,
  );

  static const monoMedium = TextStyle(
    fontFamily: 'monospace',
    fontSize: 16,
    fontWeight: FontWeight.w700,
    height: 1.1,
    letterSpacing: 0.5,
  );

  static const monoSmall = TextStyle(
    fontFamily: 'monospace',
    fontSize: 11,
    fontWeight: FontWeight.w600,
    height: 1.2,
    letterSpacing: 0.3,
  );

  // ══════════════════════════════════════════════════════════
  // OVERLINE - Small caps, section markers
  // ═════════════════════════════════════════════════════════
  static const overline = TextStyle(
    fontFamily: _fontFamily,
    fontSize: 11,
    fontWeight: FontWeight.w700,
    height: 1.3,
    letterSpacing: 1.4,
  );

  // ═════════════════════════════════════════════════════════
  // VIBRANCY HELPERS
  // Text over translucent surfaces needs slightly heavier weight
  // and higher contrast. Use these for content on materialThin/Regular/Thick.
  // ═════════════════════════════════════════════════════════
  static TextStyle vibrant(TextStyle base, {required bool isDark}) {
    if (!isDark) return base;
    return base.copyWith(
      color: AppColors.dark.textPrimary,
      fontWeight: _bumpWeight(base.fontWeight),
      letterSpacing: (base.letterSpacing ?? 0) + 0.1,
    );
  }

  static TextStyle vibrantLight(TextStyle base) => base.copyWith(
    color: AppColors.light.textPrimary,
    fontWeight: _bumpWeight(base.fontWeight),
  );

  static FontWeight _bumpWeight(FontWeight? weight) {
    final index = FontWeight.values.indexOf(weight ?? FontWeight.normal);
    return FontWeight.values[(index + 1).clamp(0, FontWeight.values.length - 1)];
  }

  // ═════════════════════════════════════════════════════════
  // RESOLVE HELPERS - Get style with color for current theme
  // ════════════════════════════════════════════════════════
  static TextStyle _resolve(TextStyle base, BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = isDark ? AppColors.dark : AppColors.light;
    return base.copyWith(color: colors.textPrimary);
  }

  static TextStyle _resolveSecondary(TextStyle base, BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = isDark ? AppColors.dark : AppColors.light;
    return base.copyWith(color: colors.textSecondary);
  }

  static TextStyle _resolveOnBrand(TextStyle base, BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = isDark ? AppColors.dark : AppColors.light;
    return base.copyWith(color: colors.textOnBrand);
  }

  // Public resolve methods
  static TextStyle displayLargeResolved(BuildContext context) =>
      _resolve(displayLarge, context);
  static TextStyle displayMediumResolved(BuildContext context) =>
      _resolve(displayMedium, context);
  static TextStyle displaySmallResolved(BuildContext context) =>
      _resolve(displaySmall, context);

  static TextStyle headlineLargeResolved(BuildContext context) =>
      _resolve(headlineLarge, context);
  static TextStyle headlineMediumResolved(BuildContext context) =>
      _resolve(headlineMedium, context);
  static TextStyle headlineSmallResolved(BuildContext context) =>
      _resolve(headlineSmall, context);

  static TextStyle bodyLargeResolved(BuildContext context) =>
      _resolve(bodyLarge, context);
  static TextStyle bodyMediumResolved(BuildContext context) =>
      _resolve(bodyMedium, context);
  static TextStyle bodySmallResolved(BuildContext context) =>
      _resolve(bodySmall, context);

  static TextStyle bodyLargeSecondaryResolved(BuildContext context) =>
      _resolveSecondary(bodyLarge, context);
  static TextStyle bodyMediumSecondaryResolved(BuildContext context) =>
      _resolveSecondary(bodyMedium, context);
  static TextStyle bodySmallSecondaryResolved(BuildContext context) =>
      _resolveSecondary(bodySmall, context);

  static TextStyle labelLargeResolved(BuildContext context) =>
      _resolve(labelLarge, context);
  static TextStyle labelMediumResolved(BuildContext context) =>
      _resolve(labelMedium, context);
  static TextStyle labelSmallResolved(BuildContext context) =>
      _resolve(labelSmall, context);

  static TextStyle monoLargeResolved(BuildContext context) =>
      _resolve(monoLarge, context);
  static TextStyle monoMediumResolved(BuildContext context) =>
      _resolve(monoMedium, context);
  static TextStyle monoSmallResolved(BuildContext context) =>
      _resolve(monoSmall, context);

  static TextStyle monoLargeOnBrand(BuildContext context) =>
      _resolveOnBrand(monoLarge, context);
  static TextStyle monoMediumOnBrand(BuildContext context) =>
      _resolveOnBrand(monoMedium, context);

  static TextStyle overlineResolved(BuildContext context) =>
      _resolve(overline, context);

  // Vibrant variants for translucent surfaces
  static TextStyle vibrantDisplayLarge(BuildContext context) =>
      vibrant(displayLargeResolved(context), isDark: Theme.of(context).brightness == Brightness.dark);
  static TextStyle vibrantBodyMedium(BuildContext context) =>
      vibrant(bodyMediumResolved(context), isDark: Theme.of(context).brightness == Brightness.dark);
  static TextStyle vibrantLabelMedium(BuildContext context) =>
      vibrant(labelMediumResolved(context), isDark: Theme.of(context).brightness == Brightness.dark);
  static TextStyle vibrantMonoMedium(BuildContext context) =>
      vibrant(monoMediumResolved(context), isDark: Theme.of(context).brightness == Brightness.dark);
}