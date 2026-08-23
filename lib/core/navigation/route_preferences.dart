/// What the router should optimise for.
enum RoutePriority {
  fastest,
  shortest,
  balanced,

  /// A distance-and-road-class preference, **not** fuel-optimal routing.
  ///
  /// Named honestly on purpose. True economy routing needs a consumption
  /// model — the vehicle's engine, its load, the gradient of every segment —
  /// and no routing engine the app talks to provides one. What this actually
  /// does is prefer shorter distance and steadier roads over outright speed,
  /// which correlates with lower consumption and is not the same claim.
  /// See [RoutePriority.description], which says so in the UI.
  economy;

  String get label => switch (this) {
    RoutePriority.fastest => 'Fastest',
    RoutePriority.shortest => 'Shortest',
    RoutePriority.balanced => 'Balanced',
    RoutePriority.economy => 'Economy',
  };

  String get description => switch (this) {
    RoutePriority.fastest => 'The quickest route, whatever the distance.',
    RoutePriority.shortest => 'The least distance, even if it takes longer.',
    RoutePriority.balanced => 'A compromise between time and distance.',
    RoutePriority.economy =>
      'Prefers shorter, steadier roads. An approximation — the router has no '
          'fuel model for your vehicle.',
  };

  static RoutePriority fromName(String? name) => RoutePriority.values
      .firstWhere((p) => p.name == name, orElse: () => RoutePriority.fastest);
}

/// Roads the user would rather not be sent down.
enum RoadAvoidance {
  tolls,
  highways,
  ferries,
  unpaved;

  String get label => switch (this) {
    RoadAvoidance.tolls => 'Avoid toll roads',
    RoadAvoidance.highways => 'Avoid highways',
    RoadAvoidance.ferries => 'Avoid ferries',
    RoadAvoidance.unpaved => 'Avoid unpaved roads',
  };

  static RoadAvoidance? fromName(String? name) =>
      RoadAvoidance.values.where((a) => a.name == name).firstOrNull;
}

/// Everything the user has said about how they want to be routed.
class RoutePreferences {
  const RoutePreferences({
    this.priority = RoutePriority.fastest,
    this.avoid = const {},
  });

  final RoutePriority priority;
  final Set<RoadAvoidance> avoid;

  RoutePreferences copyWith({
    RoutePriority? priority,
    Set<RoadAvoidance>? avoid,
  }) => RoutePreferences(
    priority: priority ?? this.priority,
    avoid: avoid ?? this.avoid,
  );

  /// A one-line summary for the route preview.
  String get summary {
    if (avoid.isEmpty) return priority.label;

    final avoided = avoid
        .map(
          (a) => switch (a) {
            RoadAvoidance.tolls => 'tolls',
            RoadAvoidance.highways => 'highways',
            RoadAvoidance.ferries => 'ferries',
            RoadAvoidance.unpaved => 'unpaved roads',
          },
        )
        .join(', ');

    return '${priority.label} · avoiding $avoided';
  }

  @override
  bool operator ==(Object other) =>
      other is RoutePreferences &&
      other.priority == priority &&
      other.avoid.length == avoid.length &&
      other.avoid.containsAll(avoid);

  @override
  int get hashCode => Object.hash(priority, Object.hashAllUnordered(avoid));
}
