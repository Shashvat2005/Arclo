import 'package:car_tracker/core/navigation/navigation_availability.dart';

/// What Home's map is being used for.
///
/// A presentation mode only. Neither value starts, stops or otherwise touches
/// a recording: the trip lifecycle belongs to TripService, and switching mode
/// mid-drive is as harmless as switching tabs.
enum HomeMode {
  /// The trip recorder. Start, pause, stop, route, stops, statistics.
  tracker,

  /// The driving view: destination search, a calculated route, and
  /// turn-by-turn guidance over the same map.
  ///
  /// Implemented, and not offered in V1.0 — see [NavigationAvailability].
  navigation;

  String get label => switch (this) {
    HomeMode.tracker => 'Tracker',
    HomeMode.navigation => 'Navigation',
  };

  /// The modes the user may actually choose between.
  ///
  /// Not [values]: Navigation is frozen for V1.0, and a segmented control is
  /// built from what can be selected rather than from what exists. Reading
  /// the flag here rather than in the widget means Home, the selector and
  /// Settings cannot disagree about whether Navigation is available.
  static List<HomeMode> get selectable =>
      NavigationAvailability.isEnabled ? values : const [HomeMode.tracker];

  /// Whether there is a choice worth showing.
  ///
  /// False in V1.0, where a one-segment control would be a button that does
  /// nothing dressed up as a choice.
  static bool get hasChoice => selectable.length > 1;
}
