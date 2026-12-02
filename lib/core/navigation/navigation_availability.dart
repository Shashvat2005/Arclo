import 'package:flutter/foundation.dart';

/// Whether Navigation is offered to the user.
///
/// **Navigation is implemented but intentionally disabled for V1.0.** The
/// implementation is retained in full and still under test: the routing and
/// geocoding abstractions, `ValhallaRoutingProvider`, `NavigationController`,
/// the progress/off-route/arrival matchers, the guidance UI,
/// `TripType.navigation` and its database columns all remain. Only the ways
/// *in* are closed — the Home mode selector, the destination search, the
/// route preview, the guidance card, the speed-limit badge and the
/// Settings › Navigation section.
///
/// TODO(navigation): re-enable by flipping [_enabled] to true, once the
/// navigation implementation has completed real-device validation. What is
/// outstanding is off-route behavior while driving and arrival detection at
/// destinations set back from the road. A debug-only field-test flag makes
/// those scenarios available without exposing them in release builds.
///
/// Deliberately a mutable field read through a getter rather than a `const`.
/// A `const false` would let the compiler treat every navigation branch as
/// dead code, and the point of a freeze is that the branches stay compiled,
/// analysed and reachable by the tests that prove they still work.
abstract final class NavigationAvailability {
  static const _fieldTestEnabled =
      kDebugMode && bool.fromEnvironment('ARCLO_NAVIGATION_FIELD_TEST');
  static bool _enabled = _fieldTestEnabled;

  /// Whether the user may reach Navigation.
  static bool get isEnabled => _enabled;

  /// Turns Navigation on for the tests that exercise the frozen
  /// implementation. Always paired with [reset] in a tearDown.
  @visibleForTesting
  static void enableForTesting() => _enabled = true;

  /// Returns to the shipped V1.0 state.
  @visibleForTesting
  static void reset() => _enabled = _fieldTestEnabled;
}
