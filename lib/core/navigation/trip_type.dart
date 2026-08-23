/// How a trip came to be recorded.
///
/// An explicit column rather than something inferred from the trip's name.
/// Guessing from a name is wrong the moment somebody calls a drive "Navigate
/// to the airport" or renames a navigation trip to "Tuesday", and it is the
/// kind of wrong that looks right in testing and fails on real data.
enum TripType {
  /// Started from Tracker: recording, with no destination.
  tracking,

  /// Started from Navigation: recording, following a planned route.
  navigation;

  String get label => switch (this) {
    TripType.tracking => 'Tracked',
    TripType.navigation => 'Navigation',
  };

  /// The short badge shown on a trip card.
  String? get badge => switch (this) {
    TripType.tracking => null,
    TripType.navigation => 'NAV',
  };

  static TripType fromName(String? name) => TripType.values.firstWhere(
    (type) => type.name == name,
    // Everything recorded before navigation existed was tracking, which is a
    // statement of fact rather than a default.
    orElse: () => TripType.tracking,
  );
}
