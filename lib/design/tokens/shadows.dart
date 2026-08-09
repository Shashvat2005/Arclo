library design.tokens.shadows;

/// Centralized elevation/shadow system for Car Tracker.
/// Minimal, intentional depth hierarchy. Relies on material, contrast,
/// and spacing more than heavy shadows.
/// Supports light and dark modes appropriately.

import 'package:flutter/material.dart';
import 'colors.dart';

class AppShadows {
  AppShadows._();

  // ═══════════════════════════════════════════════════════════════
  // SHADOW LEVELS
  // ═══════════════════════════════════════════════════════════════
  // Level 0: No shadow (flat on surface)
  // Level 1: Small floating controls (float buttons, chips)
  // Level 2: Cards, tiles, standard surfaces
  // Level 3: Sheets, modals, prominent surfaces
  // Level 4: Hero cards, critical overlays

  static const List<BoxShadow> level0 = [];

  static const List<BoxShadow> level1 = [
    BoxShadow(
      color: Color(0x14000000), // ~8% black
      blurRadius: 8,
      offset: Offset(0, 2),
    ),
  ];

  static const List<BoxShadow> level2 = [
    BoxShadow(
      color: Color(0x14000000), // ~8%
      blurRadius: 12,
      offset: Offset(0, 4),
    ),
    BoxShadow(
      color: Color(0x0A000000), // ~4%
      blurRadius: 4,
      offset: Offset(0, 1),
    ),
  ];

  static const List<BoxShadow> level3 = [
    BoxShadow(
      color: Color(0x1A000000), // ~10%
      blurRadius: 24,
      offset: Offset(0, 12),
    ),
    BoxShadow(
      color: Color(0x0D000000), // ~5%
      blurRadius: 8,
      offset: Offset(0, 4),
    ),
  ];

  static const List<BoxShadow> level4 = [
    BoxShadow(
      color: Color(0x26000000), // ~15%
      blurRadius: 32,
      offset: Offset(0, 16),
    ),
    BoxShadow(
      color: Color(0x14000000), // ~8%
      blurRadius: 12,
      offset: Offset(0, 6),
    ),
  ];

  // ═══════════════════════════════════════════════════════════════
  // COLORED SHADOWS (for brand buttons, recording states)
  // ══════════════════════════════════════════════════════════════
  static List<BoxShadow> brandLevel2(BuildContext context) {
    final colors = AppColors.of(context);
    return [
      BoxShadow(
        color: colors.brand.withValues(alpha: 0.35),
        blurRadius: 20,
        offset: const Offset(0, 8),
      ),
      BoxShadow(
        color: colors.brand.withValues(alpha: 0.15),
        blurRadius: 8,
        offset: const Offset(0, 2),
      ),
    ];
  }

  static List<BoxShadow> brandLevel3(BuildContext context) {
    final colors = AppColors.of(context);
    return [
      BoxShadow(
        color: colors.brand.withValues(alpha: 0.4),
        blurRadius: 28,
        offset: const Offset(0, 12),
      ),
      BoxShadow(
        color: colors.brand.withValues(alpha: 0.2),
        blurRadius: 12,
        offset: const Offset(0, 4),
      ),
    ];
  }

  static List<BoxShadow> recordingLevel2(BuildContext context) {
    final colors = AppColors.of(context);
    return [
      BoxShadow(
        color: colors.recording.withValues(alpha: 0.35),
        blurRadius: 20,
        offset: const Offset(0, 8),
      ),
      BoxShadow(
        color: colors.recording.withValues(alpha: 0.15),
        blurRadius: 8,
        offset: const Offset(0, 2),
      ),
    ];
  }

  static List<BoxShadow> successLevel2(BuildContext context) {
    final colors = AppColors.of(context);
    return [
      BoxShadow(
        color: colors.success.withValues(alpha: 0.3),
        blurRadius: 16,
        offset: const Offset(0, 6),
      ),
    ];
  }

  static List<BoxShadow> errorLevel2(BuildContext context) {
    final colors = AppColors.of(context);
    return [
      BoxShadow(
        color: colors.error.withValues(alpha: 0.3),
        blurRadius: 16,
        offset: const Offset(0, 6),
      ),
    ];
  }

  // ═══════════════════════════════════════════════════════════════
  // INNER HIGHLIGHT (top edge catch-light for glass surfaces)
  // ══════════════════════════════════════════════════════════════
  static const List<BoxShadow> innerHighlightLight = [
    BoxShadow(
      color: Color(0x33FFFFFF), // 20% white
      blurRadius: 1,
      offset: Offset(0, -1),
    ),
  ];

  static const List<BoxShadow> innerHighlightDark = [
    BoxShadow(
      color: Color(0x1A000000), // 10% black (subtle inner depth)
      blurRadius: 1,
      offset: Offset(0, -1),
    ),
  ];

  static List<BoxShadow> innerHighlight(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark
        ? innerHighlightDark
        : innerHighlightLight;
  }

  // ══════════════════════════════════════════════════════════════
  // RESOLVE HELPERS
  // ══════════════════════════════════════════════════════════════
  static List<BoxShadow> resolve(BuildContext context, int level) {
    switch (level) {
      case 0:
        return level0;
      case 1:
        return level1;
      case 2:
        return level2;
      case 3:
        return level3;
      case 4:
        return level4;
      default:
        return level2;
    }
  }
}