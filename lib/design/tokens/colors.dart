library design.tokens.colors;

/// Semantic color system for Car Tracker.
/// Provides light/dark variants for every semantic role.
/// Do not use literal color values in widgets; reference these tokens.

import 'package:flutter/material.dart';

/// Light mode semantic colors.
const appColorsLight = AppColorsData(
  // Brand / Primary
  brand: Color(0xFF2563EB),
  brandPressed: Color(0xFF1D4ED8),
  brandSoft: Color(0xFFDBEAFE),
  brandSoftHover: Color(0xFFBFDBFE),

  // Surfaces
  background: Color(0xFFF8FAFC),
  surfaceBase: Color(0xFFFFFFFF),
  surfaceElevated: Color(0xFFFFFFFF),
  surfaceOverlay: Color(0xFFFFFFFF),
  surfaceHover: Color(0xFFF1F5F9),

  // Translucent materials (for BackdropFilter backgrounds)
  // Alpha values are baked into the color for convenience.
  materialThin: Color(0x1A000000), // ~10% - nav bar, float buttons
  materialRegular: Color(0x26000000), // ~15% - bottom sheets, cards over map
  materialThick: Color(0x40000000), // ~25% - modal sheets
  // Borders / Dividers
  border: Color(0x0D000000), // ~5%
  borderStrong: Color(0x1A000000), // ~10%
  // Text (vibrancy handled by weight/contrast, not color alone)
  textPrimary: Color(0xFF111318),
  textSecondary: Color(0xFF64748B),
  textTertiary: Color(0xFF94A3B8),
  textOnBrand: Colors.white,
  textOnBrandPressed: Colors.white,

  // Status
  success: Color(0xFF10B981),
  successSoft: Color(0xFFD1FAE5),
  warning: Color(0xFFF59E0B),
  warningSoft: Color(0xFFFEF3C7),
  error: Color(0xFFEF4444),
  errorSoft: Color(0xFFFEE2E2),
  recording: Color(0xFFEF4444),
  recordingSoft: Color(0xFFFEE2E2),

  // Map-specific
  mapPolylineRaw: Color(0xFFFF0000),
  mapPolylineFiltered: Color(0xFF2563EB),
  mapAccuracyCircle: Color(0x262563EB),
  mapAccuracyBorder: Color(0x802563EB),
);

/// Dark mode semantic colors.
const appColorsDark = AppColorsData(
  // Brand / Primary
  brand: Color(0xFF3B82F6),
  brandPressed: Color(0xFF2563EB),
  brandSoft: Color(0xFF1E3A5F),
  brandSoftHover: Color(0xFF1E40AF),

  // Surfaces
  background: Color(0xFF121212),
  surfaceBase: Color(0xFF1C1C1E),
  surfaceElevated: Color(0xFF2C2C2E),
  surfaceOverlay: Color(0xFF1C1C1E),
  surfaceHover: Color(0xFF2C2C2E),

  // Translucent materials
  materialThin: Color(0x1AFFFFFF), // ~10%
  materialRegular: Color(0x26FFFFFF), // ~15%
  materialThick: Color(0x40FFFFFF), // ~25%
  // Borders / Dividers
  border: Color(0x14FFFFFF), // ~8%
  borderStrong: Color(0x26FFFFFF), // ~15%
  // Text
  textPrimary: Color(0xFFFFFFFF),
  textSecondary: Color(0xCCFFFFFF),
  textTertiary: Color(0x80FFFFFF),
  textOnBrand: Colors.white,
  textOnBrandPressed: Colors.white,

  // Status
  success: Color(0xFF34D399),
  successSoft: Color(0xFF064E3B),
  warning: Color(0xFFFBBF24),
  warningSoft: Color(0xFF78350F),
  error: Color(0xFFF87171),
  errorSoft: Color(0xFF7F1D1D),
  recording: Color(0xFFF87171),
  recordingSoft: Color(0xFF7F1D1D),

  // Map-specific
  mapPolylineRaw: Color(0xFFFF6B6B),
  mapPolylineFiltered: Color(0xFF60A5FA),
  mapAccuracyCircle: Color(0x263B82F6),
  mapAccuracyBorder: Color(0x803B82F6),
);

/// Holder for all semantic color roles.
/// Use [AppColors.light] or [AppColors.dark] to access.
class AppColorsData {
  // Brand / Primary
  final Color brand;
  final Color brandPressed;
  final Color brandSoft;
  final Color brandSoftHover;

  // Surfaces
  final Color background;
  final Color surfaceBase;
  final Color surfaceElevated;
  final Color surfaceOverlay;
  final Color surfaceHover;

  // Translucent materials
  final Color materialThin;
  final Color materialRegular;
  final Color materialThick;

  // Borders / Dividers
  final Color border;
  final Color borderStrong;

  // Text
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color textOnBrand;
  final Color textOnBrandPressed;

  // Status
  final Color success;
  final Color successSoft;
  final Color warning;
  final Color warningSoft;
  final Color error;
  final Color errorSoft;
  final Color recording;
  final Color recordingSoft;

  // Map-specific
  final Color mapPolylineRaw;
  final Color mapPolylineFiltered;
  final Color mapAccuracyCircle;
  final Color mapAccuracyBorder;

  const AppColorsData({
    required this.brand,
    required this.brandPressed,
    required this.brandSoft,
    required this.brandSoftHover,
    required this.background,
    required this.surfaceBase,
    required this.surfaceElevated,
    required this.surfaceOverlay,
    required this.surfaceHover,
    required this.materialThin,
    required this.materialRegular,
    required this.materialThick,
    required this.border,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.textOnBrand,
    required this.textOnBrandPressed,
    required this.success,
    required this.successSoft,
    required this.warning,
    required this.warningSoft,
    required this.error,
    required this.errorSoft,
    required this.recording,
    required this.recordingSoft,
    required this.mapPolylineRaw,
    required this.mapPolylineFiltered,
    required this.mapAccuracyCircle,
    required this.mapAccuracyBorder,
  });
}

/// Colours for content that floats on top of a map.
///
/// Theme-independent on purpose. Every other token in this file has a light
/// and a dark variant because it answers "what does the app look like"; these
/// answer "what is directly behind this control", and the map is behind it
/// whichever theme the app is in. A dark map is dark in a light app.
///
/// Resolved through [MapControlPalette], which picks the set matching the
/// current tiles. Widgets should go through that rather than reaching in here.
abstract final class AppMapColors {
  // Over pale cartography.
  static const Color surfaceOnLight = Color(0xFFFFFFFF);
  static const Color textPrimaryOnLight = Color(0xFF111318);
  static const Color textSecondaryOnLight = Color(0xFF475569);
  static const Color borderOnLight = Color(0x1F000000);

  // Over dark cartography and over imagery. Near-black rather than pure, so
  // the control still reads as a surface and not a hole in the map.
  static const Color surfaceOnDark = Color(0xFF111826);
  static const Color textPrimaryOnDark = Color(0xFFF8FAFC);
  static const Color textSecondaryOnDark = Color(0xFFCBD5E1);
  static const Color borderOnDark = Color(0x33FFFFFF);

  /// Selection, in every theme and over every surface.
  ///
  /// Pinned rather than taken from the theme's brand: the map is what this
  /// has to stand out against, and it does not get lighter because the app
  /// does. Paired with [selectionForeground] this clears 4.5:1 everywhere.
  static const Color selection = Color(0xFF2563EB);
  static const Color selectionForeground = Color(0xFFFFFFFF);

  static const Color controlShadow = Color(0x291E3A5F);
  static const Color controlShadowStrong = Color(0x66000000);
}

/// Public accessor for semantic colors.
/// Usage: `AppColors.light.brand` or `AppColors.dark.surfaceBase`
class AppColors {
  AppColors._();

  static const AppColorsData light = appColorsLight;
  static const AppColorsData dark = appColorsDark;

  /// Resolve colors for the current theme brightness.
  static AppColorsData of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }
}

/// Extension for convenient access in widgets.
extension AppColorsContext on BuildContext {
  AppColorsData get colors => AppColors.of(this);
}
