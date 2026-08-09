library design.tokens.radii;

/// Centralized corner radius system for Car Tracker.
/// Semantic names for different component types.
/// Avoids "everything is a giant pill" - uses appropriate rounding per component.

import 'package:flutter/material.dart';

class AppRadii {
  AppRadii._();

  // ═══════════════════════════════════════════════════════════════
  // SEMANTIC RADII
  // ══════════════════════════════════════════════════════════════
  static const double none = 0.0;
  static const double xs = 4.0;      // Small chips, badges, avatars
  static const double sm = 8.0;      // Buttons, input fields, small cards
  static const double md = 12.0;     // Medium cards, tiles, list items
  static const double lg = 16.0;     // Standard buttons, cards, dialogs
  static const double xl = 20.0;     // Large cards, primary surfaces
  static const double xxl = 24.0;    // Sheets, modals, major containers
  static const double xxxl = 28.0;   // Full-screen sheets, hero cards
  static const double pill = 999.0;  // Fully rounded - pills, badges, FABs

  // ══════════════════════════════════════════════════════════════
  // COMPONENT-SPECIFIC
  // ═════════════════════════════════════════════════════════════
  static const double button = lg;           // 16 - standard buttons
  static const double buttonCompact = sm;    // 8 - compact buttons
  static const double card = xl;             // 20 - content cards
  static const double cardTight = md;        // 12 - tight cards
  static const double sheet = xxl;           // 24 - bottom sheets
  static const double sheetHandle = 2.0;     // 2 - drag handle
  static const double dialog = xl;           // 20 - dialogs
  static const double inputField = lg;       // 16 - text fields
  static const double chip = pill;           // pill - chips, badges
  static const double floatButton = 19.0;    // 19 - 38px float buttons
  static const double avatar = 999.0;        // pill - circular avatars
  static const double navBarTop = 28.0;      // 28 - nav bar top corners
  static const double navBarBottom = 24.0;   // 24 - nav bar bottom corners
  static const double mapContainer = 24.0;   // 24 - map clip (if needed)
  static const double statChip = 14.0;       // 14 - stat chips in grid
  static const double progressIndicator = 4.0; // 4 - linear progress

  // ══════════════════════════════════════════════════════════════
  // BORDER RADIUS OBJECTS (for convenience)
  // ═════════════════════════════════════════════════════════════
  static const BorderRadius noneBR = BorderRadius.zero;
  static const BorderRadius xsBR = BorderRadius.all(Radius.circular(xs));
  static const BorderRadius smBR = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius mdBR = BorderRadius.all(Radius.circular(md));
  static const BorderRadius lgBR = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius xlBR = BorderRadius.all(Radius.circular(xl));
  static const BorderRadius xxlBR = BorderRadius.all(Radius.circular(xxl));
  static const BorderRadius xxxlBR = BorderRadius.all(Radius.circular(xxxl));
  static const BorderRadius pillBR = BorderRadius.all(Radius.circular(pill));

  static const BorderRadius buttonBR = BorderRadius.all(Radius.circular(button));
  static const BorderRadius buttonCompactBR = BorderRadius.all(Radius.circular(buttonCompact));
  static const BorderRadius cardBR = BorderRadius.all(Radius.circular(card));
  static const BorderRadius sheetBR = BorderRadius.vertical(top: Radius.circular(sheet));
  static const BorderRadius sheetFullBR = BorderRadius.all(Radius.circular(sheet));
  static const BorderRadius dialogBR = BorderRadius.all(Radius.circular(dialog));
  static const BorderRadius inputBR = BorderRadius.all(Radius.circular(inputField));
  static const BorderRadius chipBR = BorderRadius.all(Radius.circular(chip));
  static const BorderRadius floatButtonBR = BorderRadius.all(Radius.circular(floatButton));
  static const BorderRadius navBarBR = BorderRadius.only(
    topLeft: Radius.circular(navBarTop),
    topRight: Radius.circular(navBarTop),
    bottomLeft: Radius.circular(navBarBottom),
    bottomRight: Radius.circular(navBarBottom),
  );
  static const BorderRadius statChipBR = BorderRadius.all(Radius.circular(statChip));
}