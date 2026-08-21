/// What Home's map is being used for.
///
/// A presentation mode only. Neither value starts, stops or otherwise touches
/// a recording: the trip lifecycle belongs to TripService, and switching mode
/// mid-drive is as harmless as switching tabs.
enum HomeMode {
  /// The trip recorder. Start, pause, stop, route, stops, statistics.
  tracker,

  /// The driving view. Today it configures the camera and orientation for
  /// following a vehicle; routing, search and guidance are future work and
  /// deliberately absent.
  navigation;

  String get label => switch (this) {
    HomeMode.tracker => 'Tracker',
    HomeMode.navigation => 'Navigation',
  };
}
