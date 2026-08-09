library design.tokens.motion;

/// Centralized motion specification for Car Tracker.
/// Based on spring physics (damping + response) rather than fixed durations.
/// Supports interruptibility, velocity handoff, and reduced motion.
///
/// Apple's spring parameters (translated to Flutter):
/// - Damping ratio: 1.0 = critically damped (no overshoot), < 1.0 = bouncy
/// - Response: time to reach target (seconds), NOT duration
///
/// Flutter's SpringDescription uses mass, stiffness, damping.
/// Conversion: ω = sqrt(stiffness/mass), ζ = damping / (2 * sqrt(stiffness * mass))
/// For mass=1: stiffness = (2π/response)², damping = 2ζ * sqrt(stiffness)

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

/// Haptic feedback intensity levels.
/// Maps to Flutter's HapticFeedback static methods.
enum HapticType {
  /// Light impact - for subtle interactions (list selection, toggle).
  lightImpact,

  /// Medium impact - for standard button presses.
  mediumImpact,

  /// Heavy impact - for significant actions (delete, confirm).
  heavyImpact,

  /// Selection click - for picker wheels, discrete value changes.
  selectionClick,

  /// Success - for positive completion.
  success,

  /// Warning - for cautionary actions.
  warning,

  /// Error - for destructive/failed actions.
  error,
}

/// Triggers the appropriate haptic feedback for the given type.
void triggerHaptic(HapticType type) {
  switch (type) {
    case HapticType.lightImpact:
      HapticFeedback.lightImpact();
      break;
    case HapticType.mediumImpact:
      HapticFeedback.mediumImpact();
      break;
    case HapticType.heavyImpact:
      HapticFeedback.heavyImpact();
      break;
    case HapticType.selectionClick:
      HapticFeedback.selectionClick();
      break;
    case HapticType.success:
      HapticFeedback.lightImpact();
      break;
    case HapticType.warning:
      HapticFeedback.mediumImpact();
      break;
    case HapticType.error:
      HapticFeedback.heavyImpact();
      break;
  }
}

class AppMotion {
  AppMotion._();

  // ═══════════════════════════════════════════════════════════════
  // SPRING SPECIFICATIONS (semantic, not raw physics)
  // ═══════════════════════════════════════════════════════════════
  // Critically damped (ζ = 1.0) - default for most UI
  // No overshoot, graceful settle. Use for: nav transitions, sheet snap,
  // card expand/collapse, button press, fade/scale.
  static const SpringSpec standard = SpringSpec(
    damping: 1.0,
    response: 0.35,
  );

  static const SpringSpec quick = SpringSpec(
    damping: 1.0,
    response: 0.22,
  );

  static const SpringSpec gentle = SpringSpec(
    damping: 1.0,
    response: 0.5,
  );

  // Under-damped (ζ < 1.0) - for momentum-driven interactions
  // Slight overshoot feels physical. Use for: flick gestures, draggable sheets,
  // throw animations, momentum projection.
  static const SpringSpec springy = SpringSpec(
    damping: 0.82,
    response: 0.35,
  );

  static const SpringSpec sheet = SpringSpec(
    damping: 0.8,
    response: 0.3,
  );

  static const SpringSpec flick = SpringSpec(
    damping: 0.75,
    response: 0.4,
  );

  // Press feedback - instant response
  // Very fast, critically damped. Use for: button press scale, icon tap.
  static const SpringSpec press = SpringSpec(
    damping: 1.0,
    response: 0.1,
  );

  // Rubber-band resistance at boundaries
  // Higher damping, quick response. Use for: sheet overscroll, edge resistance.
  static const SpringSpec rubberBand = SpringSpec(
    damping: 0.9,
    response: 0.18,
  );

  // Page/route transitions
  static const SpringSpec pagePush = SpringSpec(
    damping: 1.0,
    response: 0.4,
  );

  static const SpringSpec pagePop = SpringSpec(
    damping: 1.0,
    response: 0.3,
  );

  // ═══════════════════════════════════════════════════════════════
  // REDUCED MOTION VARIANTS
  // ═══════════════════════════════════════════════════════════════
  // When reduced motion is enabled, springs become quick cross-fades
  // or minimal movements. No overshoot, no momentum.
  static const SpringSpec reducedStandard = SpringSpec(
    damping: 1.0,
    response: 0.15,
  );

  static const SpringSpec reducedQuick = SpringSpec(
    damping: 1.0,
    response: 0.1,
  );

  static const SpringSpec reducedGentle = SpringSpec(
    damping: 1.0,
    response: 0.2,
  );

  // ═══════════════════════════════════════════════════════════════
  // TRANSFORM VALUES (for press, hover, drag states)
  // ═══════════════════════════════════════════════════════════════
  static const double pressScale = 0.94;
  static const double pressScaleStrong = 0.9;
  static const double hoverScale = 1.02;
  static const double activeScale = 0.96;
  static const double dragScale = 0.98;

  // ═══════════════════════════════════════════════════════════════
  // OPACITY VALUES
  // ══════════════════════════════════════════════════════════════
  static const double disabledOpacity = 0.48;
  static const double pressedOpacity = 0.8;
  static const double hoverOpacity = 0.9;
  static const double inactiveOpacity = 0.6;

  // ══════════════════════════════════════════════════════════════
  // STAGGER DELAYS (for list/item entrance animations)
  // ═════════════════════════════════════════════════════════════
  static const Duration staggerDelay = Duration(milliseconds: 40);
  static const Duration staggerDelayFast = Duration(milliseconds: 20);
  static const Duration entranceDelay = Duration(milliseconds: 80);
}

/// Spring specification using designer-friendly parameters.
/// Converted to SpringDescription at use site.
class SpringSpec {
  final double damping;   // ζ (zeta) - 0.75 to 1.0 typically
  final double response;  // seconds to reach target - 0.1 to 0.5 typically

  const SpringSpec({
    required this.damping,
    required this.response,
  });

  /// Convert to Flutter's SpringDescription (mass = 1).
  SpringDescription get description {
    // ωₙ = 2π / response
    // stiffness = ωₙ² (since mass = 1)
    // damping = 2 * ζ * ωₙ (since mass = 1)
    final omega = 2 * 3.141592653589793 / response;
    final stiffness = omega * omega;
    final dampingValue = 2 * damping * omega;
    return SpringDescription(
      mass: 1.0,
      stiffness: stiffness,
      damping: dampingValue,
    );
  }

  /// Create a SpringSimulation from current value to target.
  SpringSimulation simulation({
    required double from,
    required double to,
    double velocity = 0.0,
  }) {
    return SpringSimulation(description, from, to, velocity);
  }

  /// Create an AnimationController pre-configured with this spring.
  AnimationController createController({
    required TickerProvider vsync,
    double initialValue = 0.0,
  }) {
    return AnimationController(
      vsync: vsync,
      duration: const Duration(milliseconds: 1), // overridden by simulation
      value: initialValue,
    );
  }

  /// Resolve to reduced-motion variant if needed.
  /// Uses identity comparison since these are const objects.
  SpringSpec resolveReduced(bool reduceMotion) {
    if (!reduceMotion) return this;
    if (identical(this, AppMotion.standard)) return AppMotion.reducedStandard;
    if (identical(this, AppMotion.quick)) return AppMotion.reducedQuick;
    if (identical(this, AppMotion.gentle)) return AppMotion.reducedGentle;
    return AppMotion.reducedStandard;
  }
}

/// Extension for easy access in widgets.
extension AppMotionContext on BuildContext {
  bool get reduceMotion => MediaQuery.of(this).disableAnimations;

  SpringSpec get standardMotion => AppMotion.standard.resolveReduced(reduceMotion);
  SpringSpec get quickMotion => AppMotion.quick.resolveReduced(reduceMotion);
  SpringSpec get gentleMotion => AppMotion.gentle.resolveReduced(reduceMotion);
  SpringSpec get springyMotion => AppMotion.springy.resolveReduced(reduceMotion);
  SpringSpec get sheetMotion => AppMotion.sheet.resolveReduced(reduceMotion);
  SpringSpec get flickMotion => AppMotion.flick.resolveReduced(reduceMotion);
  SpringSpec get pressMotion => AppMotion.press.resolveReduced(reduceMotion);
  SpringSpec get rubberBandMotion => AppMotion.rubberBand.resolveReduced(reduceMotion);
  SpringSpec get pagePushMotion => AppMotion.pagePush.resolveReduced(reduceMotion);
  SpringSpec get pagePopMotion => AppMotion.pagePop.resolveReduced(reduceMotion);
}