import 'package:car_tracker/core/location/route_view.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/shadows.dart';
import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/core/location/route_segments.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/trip_analysis.dart';
import 'package:car_tracker/screens/shared/app_tile_layer.dart';
import 'package:car_tracker/screens/trip_details/widgets/stop_list.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_detail_format.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// Which polylines the route map draws.
enum RouteLayer {
  filtered(RouteView.filtered),
  raw(RouteView.original),
  both(RouteView.both);

  const RouteLayer(this.view);

  final RouteView view;

  static RouteLayer fromView(RouteView view) =>
      values.firstWhere((layer) => layer.view == view);
}

/// Overrides the map's single corner control.
///
/// Lets each host decide what that button does — expand to full screen, or
/// return from it — without the map itself knowing about navigation.
class MapCornerAction {
  const MapCornerAction({
    required this.icon,
    required this.tooltip,
    required this.semanticLabel,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final String semanticLabel;
  final VoidCallback onPressed;
}

/// Interactive route map for a completed trip.
///
/// Reuses flutter_map and the shared map colour tokens; it does not touch the
/// recording pipeline or the live map used by Home.
class TripRouteMap extends StatefulWidget {
  const TripRouteMap({
    super.key,
    required this.rawPoints,
    required this.filteredPoints,
    required this.layer,
    this.stops = const [],
    this.height = 280,
    this.cornerAction,
    this.controlPadding = const EdgeInsets.all(AppSpacing.tight),
    this.fitPadding = const EdgeInsets.all(AppSpacing.xl),
  });

  /// The original track when it was saved, in order.
  final List<LocationPoint> rawPoints;

  /// The accepted track when it was saved.
  final List<LocationPoint> filteredPoints;

  final RouteLayer layer;

  /// Confirmed stops to pin on the route.
  ///
  /// The very same [TripStop] objects the Stops section lists, so the map
  /// cannot disagree with it: each one carries the best-accuracy position the
  /// detector settled on, and nothing here recomputes a stop from route
  /// geometry. Candidates that never crossed the threshold never reach this
  /// list and so are never pinned.
  final List<TripStop> stops;

  /// Fixed height for the embedded map. Null lets the map fill its parent,
  /// which is what the full-screen presentation needs.
  final double? height;

  /// Replaces the default fit-route corner control. Navigation is owned by the
  /// host through this, never by the map surface, so tapping the map only ever
  /// interacts with the map.
  final MapCornerAction? cornerAction;

  /// Inset for the corner control. Full screen passes the safe-area top so the
  /// button clears the status bar and notch.
  final EdgeInsets controlPadding;

  /// Padding used when framing the route, for both the initial camera and the
  /// fit-route action. Full screen widens it so the track is not hidden behind
  /// the corner control or the stats card.
  final EdgeInsets fitPadding;

  @override
  State<TripRouteMap> createState() => TripRouteMapState();
}

class TripRouteMapState extends State<TripRouteMap> {
  final MapController _controller = MapController();
  bool _ready = false;

  /// The live map camera, for hosts and tests that need to inspect framing.
  MapController get mapController => _controller;

  /// The route broken at any interval the recording could not account for, so
  /// an outage or an interruption reads as a gap rather than a straight line
  /// drawn through country the vehicle may never have crossed.
  List<List<LatLng>> get _rawSegments => splitRouteAtGaps(widget.rawPoints);

  List<List<LatLng>> get _filteredSegments =>
      splitRouteAtGaps(widget.filteredPoints);

  List<LocationPoint> get _endpointTrack =>
      widget.layer.view.showsFiltered && widget.filteredPoints.isNotEmpty
      ? widget.filteredPoints
      : widget.rawPoints;

  LatLngBounds? get _bounds {
    final points = [
      if (widget.layer.view.showsOriginal)
        for (final point in widget.rawPoints) point.latLng,
      if (widget.layer.view.showsFiltered)
        for (final point in widget.filteredPoints) point.latLng,
    ];
    if (points.isEmpty) return null;
    if (points.length == 1) {
      return LatLngBounds(points.first, points.first);
    }
    return LatLngBounds.fromPoints(points);
  }

  /// Frames the whole route. Exposed so the section header button can call it.
  void fitRoute() {
    final bounds = _bounds;
    if (bounds == null || !_ready) return;

    _controller.fitCamera(
      CameraFit.bounds(bounds: bounds, padding: widget.fitPadding, maxZoom: 17),
    );
  }

  @override
  void didUpdateWidget(TripRouteMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Re-frame when the visible track changes, so switching to Raw still
    // shows the whole thing.
    if (oldWidget.layer != widget.layer) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) fitRoute();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final bounds = _bounds;

    final showRaw = widget.layer.view.showsOriginal;
    final showFiltered = widget.layer.view.showsFiltered;

    final endpoints = _endpointTrack;
    final start = endpoints.firstOrNull?.latLng;
    final end = endpoints.length > 1 ? endpoints.last.latLng : null;
    final action = widget.cornerAction;

    // The corner control and the attribution float over these tiles too, so
    // they get the same map-aware treatment as Home's.
    final map = MapContrastScope(
      child: Stack(
        children: [
          Positioned.fill(
            child: FlutterMap(
              mapController: _controller,
              options: MapOptions(
                initialCameraFit: bounds == null
                    ? null
                    : CameraFit.bounds(
                        bounds: bounds,
                        padding: widget.fitPadding,
                        maxZoom: 17,
                      ),
                initialCenter: start ?? const LatLng(25.2048, 55.2708),
                initialZoom: 14,
                onMapReady: () {
                  if (mounted) setState(() => _ready = true);
                },
                interactionOptions: const InteractionOptions(
                  // Pan and zoom only; rotation would fight the page scroll.
                  flags:
                      InteractiveFlag.pinchZoom |
                      InteractiveFlag.drag |
                      InteractiveFlag.doubleTapZoom |
                      InteractiveFlag.pinchMove,
                ),
              ),
              children: [
                const AppTileLayer(),
                PolylineLayer(
                  polylines: [
                    if (showRaw)
                      for (final segment in _rawSegments)
                        if (segment.length >= 2)
                          Polyline(
                            points: segment,
                            strokeWidth: widget.layer == RouteLayer.both
                                ? 5
                                : 4,
                            color: colors.mapPolylineRaw.withValues(
                              alpha: widget.layer == RouteLayer.both
                                  ? 0.55
                                  : 0.9,
                            ),
                          ),
                    if (showFiltered)
                      for (final segment in _filteredSegments)
                        if (segment.length >= 2)
                          Polyline(
                            points: segment,
                            strokeWidth: 3.5,
                            color: colors.mapPolylineFiltered,
                          ),
                  ],
                ),
                // Stops sit under the endpoints: where a trip begins and ends
                // at the same place as a stop, the endpoint is the one that
                // should stay legible.
                if (widget.stops.isNotEmpty)
                  MarkerLayer(
                    markers: [
                      for (var i = 0; i < widget.stops.length; i++)
                        Marker(
                          point: widget.stops[i].position,
                          width: 26,
                          height: 26,
                          child: _StopPin(index: i + 1, stop: widget.stops[i]),
                        ),
                    ],
                  ),
                if (start != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: start,
                        width: 18,
                        height: 18,
                        child: _EndpointDot(color: colors.success),
                      ),
                      if (end != null)
                        Marker(
                          point: end,
                          width: 18,
                          height: 18,
                          child: _EndpointDot(color: colors.error),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          const Positioned.fill(
            child: IgnorePointer(child: MapProviderNotice()),
          ),

          // Whatever the current provider's licence requires, in the corner the
          // route controls leave free.
          const Positioned(
            left: AppSpacing.sm,
            bottom: AppSpacing.sm,
            child: IgnorePointer(child: MapAttribution()),
          ),

          // A single corner control. Defaults to fit-route; hosts can swap in
          // expand or close without changing its styling or position.
          Positioned.fill(
            child: Padding(
              padding: widget.controlPadding,
              child: Align(
                alignment: Alignment.topRight,
                child: MapFloatButton(
                  icon: Icon(action?.icon ?? Icons.crop_free_rounded),
                  tooltip: action?.tooltip ?? 'Fit route',
                  semanticLabel:
                      action?.semanticLabel ?? 'Zoom to fit the whole route',
                  hapticType: HapticType.selectionClick,
                  onPressed: action?.onPressed ?? fitRoute,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    final height = widget.height;
    return height == null ? map : SizedBox(height: height, child: map);
  }
}

/// A confirmed stop, pinned on the route.
///
/// Numbered to match the Stops section, and deliberately quieter than the
/// start and end dots: a trip through town can have several, and they are
/// context for the route rather than the point of it. Tapping opens the same
/// sheet the Stops list opens, from the same [TripStop].
class _StopPin extends StatelessWidget {
  const _StopPin({required this.index, required this.stop});

  final int index;
  final TripStop stop;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Semantics(
      button: true,
      label:
          'Stop $index, ${TripDetailFormat.spokenDuration(stop.duration)}. '
          'Show details',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () {
          triggerHaptic(HapticType.lightImpact);
          showStopDetail(context, index: index, stop: stop);
        },
        child: Container(
          decoration: BoxDecoration(
            color: colors.surfaceBase,
            shape: BoxShape.circle,
            border: Border.all(color: colors.warning, width: 2),
            boxShadow: AppShadows.level1,
          ),
          alignment: Alignment.center,
          child: Text(
            '$index',
            style: AppTypography.labelSmall.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

/// Start/end marker.
class _EndpointDot extends StatelessWidget {
  const _EndpointDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: [
          BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 6),
        ],
      ),
    );
  }
}

/// Legend explaining the raw vs filtered colours.
class RouteMapLegend extends StatelessWidget {
  const RouteMapLegend({super.key, required this.layer});

  final RouteLayer layer;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.buttonCardGap),
      child: Wrap(
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.tight,
        children: [
          if (layer.view.showsOriginal)
            _LegendItem(color: colors.mapPolylineRaw, label: 'Original'),
          if (layer.view.showsFiltered)
            _LegendItem(color: colors.mapPolylineFiltered, label: 'Filtered'),
          _LegendItem(color: colors.success, label: 'Start'),
          _LegendItem(color: colors.error, label: 'End'),
        ],
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: AppSpacing.xs + 2),
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: colors.textSecondary),
        ),
      ],
    );
  }
}
