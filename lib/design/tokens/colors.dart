library;

/// Semantic color system for Arclo.
/// Provides light/dark variants for every semantic role.
/// Do not use literal color values in widgets; reference these tokens.

import 'package:flutter/material.dart';

/// Light mode semantic colors.
const appColorsLight = AppColorsData(
  // Brand / Primary
  brand: Color(0xFF002FA7),
  brandPressed: Color(0xFF00247F),
  brandSoft: Color(0xFFE7EEFF),
  brandSoftHover: Color(0xFFD7E3FF),

  // Surfaces
  background: Color(0xFFF7F7F8),
  surfaceBase: Color(0xFFFFFFFF),
  surfaceElevated: Color(0xFFFFFFFF),
  surfaceOverlay: Color(0xFFFFFFFF),
  surfaceHover: Color(0xFFEEEEF1),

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
  textSecondary: Color(0xFF525766),
  textTertiary: Color(0xFF626776),
  textOnBrand: Colors.white,
  textOnBrandPressed: Colors.white,

  // Status
  success: Color(0xFF10B981),
  successSoft: Color(0xFFD1FAE5),
  warning: Color(0xFFF59E0B),
  warningSoft: Color(0xFFFEF3C7),
  error: Color(0xFFB32636),
  errorSoft: Color(0xFFFEE2E2),
  recording: Color(0xFFB32636),
  recordingSoft: Color(0xFFFEE2E2),

  // Map-specific
  mapPolylineRaw: Color(0xFFFF0000),
  mapPolylineFiltered: Color(0xFF002FA7),
  mapAccuracyCircle: Color(0x26002FA7),
  mapAccuracyBorder: Color(0x80002FA7),
);

/// Dark mode semantic colors.
const appColorsDark = AppColorsData(
  // Brand / Primary
  brand: Color(0xFF8DACFF),
  brandPressed: Color(0xFFB0C5FF),
  brandSoft: Color(0xFF263755),
  brandSoftHover: Color(0xFF2B4578),

  // Surfaces
  background: Color(0xFF121316),
  surfaceBase: Color(0xFF1D1E23),
  surfaceElevated: Color(0xFF282A31),
  surfaceOverlay: Color(0xFF1D1E23),
  surfaceHover: Color(0xFF282A31),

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
  textTertiary: Color(0xA6FFFFFF),
  textOnBrand: Color(0xFF111A30),
  textOnBrandPressed: Color(0xFF111A30),

  // Status
  success: Color(0xFF34D399),
  successSoft: Color(0xFF064E3B),
  warning: Color(0xFFFBBF24),
  warningSoft: Color(0xFF78350F),
  error: Color(0xFFFFA1A9),
  errorSoft: Color(0xFF7F1D1D),
  recording: Color(0xFFFFA1A9),
  recordingSoft: Color(0xFF7F1D1D),

  // Map-specific
  mapPolylineRaw: Color(0xFFFF6B6B),
  mapPolylineFiltered: Color(0xFF60A5FA),
  mapAccuracyCircle: Color(0x268DACFF),
  mapAccuracyBorder: Color(0x808DACFF),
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
  static const Color textPrimaryOnDark = Color(0xFFF7F7F8);
  static const Color textSecondaryOnDark = Color(0xFFCBD5E1);
  static const Color borderOnDark = Color(0x33FFFFFF);

  /// Selection, in every theme and over every surface.
  ///
  /// Pinned rather than taken from the theme's brand: the map is what this
  /// has to stand out against, and it does not get lighter because the app
  /// does. Paired with [selectionForeground] this clears 4.5:1 everywhere.
  static const Color selection = Color(0xFF002FA7);
  static const Color selectionForeground = Color(0xFFFFFFFF);

  static const Color controlShadow = Color(0x291E3A5F);
  static const Color controlShadowStrong = Color(0x66000000);

  static const Color vehicleMarkerOnLight = Color(0xFF1D4ED8);
  static const Color vehicleMarkerOnDark = Color(0xFF93C5FD);
  static const Color vehicleMarkerOnImagery = Color(0xFF60A5FA);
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
