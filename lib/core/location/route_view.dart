import 'package:flutter/material.dart';

/// Which version of a recorded route is drawn.
///
/// A trip now holds two tracks rather than one. Every usable fix is stored,
/// carrying the filter's verdict, so there is the route the filter accepted —
/// what distance and speed are measured from — and there is everything the
/// sensor actually reported, drift and all.
///
/// Neither is "the" route. The filtered one answers "where did I go"; the
/// original answers "what did the GPS see", which is the only way to tell a
/// genuine detour from a bad fix. So the choice belongs to the user.
enum RouteView {
  /// Only the fixes that joined the route.
  filtered,

  /// Only what the sensor reported, unfiltered.
  original,

  /// Both, the original underneath the route it produced.
  both;

  String get label => switch (this) {
    RouteView.filtered => 'Filtered',
    RouteView.original => 'Original',
    RouteView.both => 'Both',
  };

  String get description => switch (this) {
    RouteView.filtered =>
      'The route the filter accepted. What distance is measured from.',
    RouteView.original =>
      'Every fix the sensor reported, including the ones filtered out.',
    RouteView.both => 'The original underneath the filtered route.',
  };

  IconData get icon => switch (this) {
    RouteView.filtered => Icons.show_chart_rounded,
    RouteView.original => Icons.blur_on_rounded,
    RouteView.both => Icons.layers_rounded,
  };

  /// Whether the accepted route is drawn.
  bool get showsFiltered => this != RouteView.original;

  /// Whether the unfiltered track is drawn.
  bool get showsOriginal => this != RouteView.filtered;

  /// The filtered route. It is what every number on the screen refers to, so
  /// showing it by default keeps the picture and the figures agreeing.
  static const RouteView defaultView = RouteView.filtered;

  static RouteView fromName(String? name) =>
      values.firstWhere((view) => view.name == name, orElse: () => defaultView);

  String semanticLabel({required bool isSelected}) =>
      '$label route${isSelected ? ', selected' : ''}';
}
