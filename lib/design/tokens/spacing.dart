library design.tokens.spacing;

/// Centralized spacing system for Car Tracker.
/// Based on a 4-point grid. All values are multiples of 4.
/// Use semantic names rather than raw numbers.

import 'package:flutter/material.dart';

class AppSpacing {
  AppSpacing._();

  // ═══════════════════════════════════════════════════════════════
  // BASE GRID - 4pt increments
  // ═══════════════════════════════════════════════════════════════
  static const double xs = 4.0;     // 1×
  static const double sm = 8.0;     // 2×
  static const double md = 16.0;    // 4×
  static const double mdHalf = 12.0; // 3× - for button/card gaps
  static const double lg = 24.0;    // 6×
  static const double xl = 32.0;    // 8×
  static const double xxl = 48.0;   // 12×
  static const double xxxl = 64.0;  // 16×

  // ════════════════════════════════════════════════════════════════
  // SEMANTIC SPACING - Named for intent
  // ═══════════════════════════════════════════════════════════════
  static const double inline = xs;        // 4 - tight inline gaps
  static const double tight = sm;         // 8 - related elements
  static const double buttonCardGap = mdHalf; // 12 - button/card gap
  static const double comfortable = md;   // 16 - standard gap
  static const double relaxed = lg;       // 24 - section separation
  static const double section = xl;       // 32 - major sections
  static const double screen = xl;        // 32 - screen edge padding
  static const double screenTight = lg;   // 24 - tighter screen padding

  // ════════════════════════════════════════════════════════════════
  // COMPONENT PADDING
  // ═══════════════════════════════════════════════════════════════
  static const EdgeInsets card = EdgeInsets.all(md);           // 16
  static const EdgeInsets cardTight = EdgeInsets.all(sm);      // 8
  static const EdgeInsets cardLoose = EdgeInsets.all(lg);      // 24
  static const EdgeInsets button = EdgeInsets.symmetric(horizontal: 24, vertical: 16);
  static const EdgeInsets buttonCompact = EdgeInsets.symmetric(horizontal: 16, vertical: 12);
  static const EdgeInsets buttonSmall = EdgeInsets.symmetric(horizontal: 12, vertical: 8);
  static const EdgeInsets listItem = EdgeInsets.symmetric(horizontal: md, vertical: sm);
  static const EdgeInsets sheet = EdgeInsets.fromLTRB(md, lg, md, xl);
  static const EdgeInsets screenPadding = EdgeInsets.all(screen);
  static const EdgeInsets screenPaddingHorizontal = EdgeInsets.symmetric(horizontal: screen);

  // ═══════════════════════════════════════════════════════════════
  // LIST / GRID SPACING
  // ═══════════════════════════════════════════════════════════════
  static const double listItemGap = sm;        // 8 - between list items
  static const double listSectionGap = lg;     // 24 - between sections
  static const double gridCrossAxis = sm;      // 8
  static const double gridMainAxis = sm;       // 8

  // ════════════════════════════════════════════════════════════════
  // NAVIGATION / BAR DIMENSIONS
  // ════════════════════════════════════════════════════════════════
  static const double navBarHeight = 72.0;
  static const double navBarHeightCompact = 64.0;
  static const double navBarItemPadding = 10.0;
  static const double navBarHorizontalInset = 12.0;
  static const double navBarBottomInset = 12.0;
  static const double navBarInternalHorizontalPadding = 8.0;
  static const double navBarInternalVerticalPadding = 4.0;
  static const double floatButtonSize = 38.0;
  static const double actionButtonHeight = 52.0;
  static const double topBarHeight = 56.0;
  static const double bottomSheetPeekHeight = 100.0;
  static const double bottomSheetHalfHeightRatio = 0.5;
  static const double bottomSheetFullHeightRatio = 0.9;

  // ════════════════════════════════════════════════════════════════
  // ICON SIZES
  // ══════════════════════════════════════════════════════════════
  static const double iconXs = 14.0;
  static const double iconSm = 18.0;
  static const double iconMd = 22.0;
  static const double iconLg = 24.0;
  static const double iconXl = 28.0;
  static const double iconXxl = 32.0;

  // ═══════════════════════════════════════════════════════════════
  // AVATAR / THUMBNAIL SIZES
  // ═════════════════════════════════════════════════════════════
  static const double avatarSm = 32.0;
  static const double avatarMd = 40.0;
  static const double avatarLg = 56.0;
  static const double avatarXl = 72.0;

  // ═══════════════════════════════════════════════════════════════
  // HOME SHEET DIMENSIONS
  // ═══════════════════════════════════════════════════════════════
  static const double homeSheetCollapsedFraction = 0.15;
  static const double homeSheetHalfFraction = 0.45;
  static const double homeSheetExpandedFraction = 0.85;
  static const double homeSheetHandleHeight = 24.0;
  static const double homeSheetHandleRadius = 2.0;
  static const double homeSheetBorderRadius = 24.0;
  static const double homeSheetContentPadding = 16.0;
  static const double homeSheetHandlePadding = 8.0;
  static const double homeSheetContentGap = 16.0;
  static const double homeSheetSectionGap = 24.0;
  static const double homeSheetButtonGap = 12.0;
  static const double homeSheetMapControlSize = 38.0;
  static const double homeSheetMapControlGap = 8.0;
}