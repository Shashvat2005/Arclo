import 'package:flutter/material.dart';

/// Which version of a recorded route is drawn.
///
/// The original track contains every usable GPS fix. The filtered track
/// contains the fixes accepted for trip statistics. This choice is used both
/// for display and for saving a finished recording.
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

  /// Older routes predate an explicit save choice. Rejected fixes indicate
  /// that those trips retained the original track.
  static RouteView forSavedRoute(
    RouteView? saved, {
    required bool hasRejectedPoints,
  }) => saved ?? (hasRejectedPoints ? both : filtered);

  String semanticLabel({required bool isSelected}) =>
      '$label route${isSelected ? ', selected' : ''}';
}
