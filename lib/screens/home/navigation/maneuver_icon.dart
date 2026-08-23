import 'package:car_tracker/core/navigation/route_models.dart';
import 'package:flutter/material.dart';

/// The arrow for one instruction.
///
/// A pure lookup, kept out of the card so the card is about layout. Every
/// maneuver resolves to something: an unknown type gets a straight arrow
/// rather than an empty box, because a missing glyph on a guidance card
/// reads as a broken app at exactly the moment the driver needs it.
abstract final class ManeuverIcon {
  static IconData forManeuver(Maneuver maneuver) {
    if (maneuver.type == ManeuverType.destination) {
      return Icons.place_rounded;
    }
    if (maneuver.type == ManeuverType.roundabout ||
        maneuver.type == ManeuverType.roundaboutExit) {
      return Icons.roundabout_right_rounded;
    }
    if (maneuver.type == ManeuverType.merge) return Icons.merge_rounded;
    if (maneuver.type == ManeuverType.depart) {
      return Icons.navigation_rounded;
    }
    if (maneuver.type == ManeuverType.transit) {
      return Icons.directions_transit_rounded;
    }

    return switch (maneuver.modifier) {
      ManeuverModifier.left => Icons.turn_left_rounded,
      ManeuverModifier.slightLeft => Icons.turn_slight_left_rounded,
      ManeuverModifier.sharpLeft => Icons.turn_sharp_left_rounded,
      ManeuverModifier.right => Icons.turn_right_rounded,
      ManeuverModifier.slightRight => Icons.turn_slight_right_rounded,
      ManeuverModifier.sharpRight => Icons.turn_sharp_right_rounded,
      ManeuverModifier.uTurn => Icons.u_turn_left_rounded,
      ManeuverModifier.straight ||
      ManeuverModifier.none => Icons.straight_rounded,
    };
  }

  /// What a screen reader should say for the icon.
  ///
  /// The card announces the whole instruction, so this exists for the few
  /// places an arrow stands on its own.
  static String describe(Maneuver maneuver) => maneuver.shortInstruction;
}
