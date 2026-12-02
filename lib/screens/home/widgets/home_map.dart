import 'package:car_tracker/core/orientation/map_orientation.dart';
import 'package:car_tracker/screens/home/navigation/navigation_route_layer.dart';
import 'package:car_tracker/screens/saved_places/saved_place_layer.dart';
import 'package:car_tracker/screens/shared/app_tile_layer.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/core/location/route_view.dart';
import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/utils/finite_value.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class HomeMap extends StatelessWidget {
  const HomeMap({
    super.key,
    required this.mapController,
    required this.rawSegments,
    required this.filteredSegments,
    required this.currentPoint,
    this.initialLocation,
    this.attributionBottomInset = AppSpacing.sm,
    this.routeView = RouteView.defaultView,
    this.isTracking = false,
    this.accuracy = 0.0,
    this.markerBearing,
    this.markerBearingUpdates,
    this.onUserMovedMap,
    this.onMapReady,
    this.navigationLayer,
    this.chosenPoint,
    this.onMapTap,
    this.onMapLongPress,
  });

  final MapController mapController;
  final double attributionBottomInset;

  /// The recorded route, already broken wherever the recording could not
  /// account for the interval — a tunnel, an outage, or an interruption the
  /// trip was resumed from. Each run is drawn on its own so no line is ever
  /// invented across ground the vehicle may not have covered.
  final List<List<LatLng>> rawSegments;
  final List<List<LatLng>> filteredSegments;

  /// Which of the two tracks to draw. Affects drawing only — both are recorded
  /// whatever this says.
  final RouteView routeView;
  final LocationPoint? currentPoint;
  final LocationPoint? initialLocation;
  final bool isTracking;
  final double accuracy;

  /// Resolved heading for the live marker, in degrees clockwise from north.
  /// Null displays a dot until a heading is known.
  final double? markerBearing;

  /// Animated heading from the host. Only the marker needs to repaint.
  final ValueListenable<double?>? markerBearingUpdates;

  /// Fired when the user drags, pinches or rotates the map themselves, which
  /// is what ends follow mode. Programmatic camera moves do not fire it.
  final VoidCallback? onUserMovedMap;

  /// Fired once the map has laid out.
  ///
  /// Until then its controller has no camera, and asking for one throws. The
  /// host needs to know, because headings can arrive before the first frame.
  final VoidCallback? onMapReady;

  /// The planned route, when navigating.
  ///
  /// Passed in as a widget rather than as route data, so this map knows
  /// nothing about routing: it places a layer somebody else built, in the
  /// right place in the stacking order.
  final Widget? navigationLayer;

  /// A pin the user is placing by tapping.
  final LatLng? chosenPoint;

  /// Set only while choosing a destination on the map.
  final void Function(LatLng)? onMapTap;
  final void Function(LatLng)? onMapLongPress;

  @override
  Widget build(BuildContext context) {
    final center =
        _safeLatLng(initialLocation) ?? const LatLng(25.2048, 55.2708);
    final markerPoint = _safeLatLng(currentPoint);
    final safeAccuracy = FiniteValue.doubleValue(accuracy, min: 0);

    return Stack(
      children: [
        Positioned.fill(
          child: _buildMap(context, center, markerPoint, safeAccuracy),
        ),
        // Sits above the map, never inside it: a provider that cannot draw is
        // a map problem, and the recording underneath carries on regardless.
        const Positioned.fill(child: IgnorePointer(child: MapProviderNotice())),

        // Credit, bottom-left, where every map puts it. Not optional: the
        // default provider is OpenStreetMap, whose licence requires it, and
        // MapTiler's terms require theirs. The widget draws nothing when the
        // current provider asks for no attribution.
        Positioned(
          left: MediaQuery.paddingOf(context).left + AppSpacing.sm,
          bottom: attributionBottomInset,
          child: const IgnorePointer(child: MapAttribution()),
        ),
      ],
    );
  }

  Widget _buildMap(
    BuildContext context,
    LatLng center,
    LatLng? markerPoint,
    double safeAccuracy,
  ) {
    final bearingUpdates = markerBearingUpdates;
    final markerColor = MapContrastScope.vehicleMarkerColorOf(context);
    return FlutterMap(
      mapController: mapController,
      options: MapOptions(
        initialCenter: center,
        initialZoom: 14,
        onPositionChanged: (camera, hasGesture) {
          // Which offline archive applies depends on how far in the map is:
          // a city archive that starts at z10 must not be asked to draw the
          // whole country. Rounded and de-duplicated inside the service, so
          // a pinch does not re-resolve the basemap every frame.
          MapSettingsService.instance.setZoom(camera.zoom);

          // hasGesture separates the user's own panning from the camera moves
          // this app makes while following, so following only ends when the
          // user actually takes hold of the map.
          if (hasGesture) onUserMovedMap?.call();
        },
        onMapReady: onMapReady,
        onTap: onMapTap == null ? null : (_, point) => onMapTap!(point),
        onLongPress: onMapLongPress == null
            ? null
            : (_, point) => onMapLongPress!(point),
      ),
      children: [
        const AppTileLayer(),

        // Under the recorded track on purpose: the plan is context, and what
        // the vehicle actually did belongs on top of it.
        if (navigationLayer != null) navigationLayer!,
        if (chosenPoint != null) DestinationPreviewMarker(point: chosenPoint!),
        PolylineLayer(
          polylines: [
            // The original goes down first so the filtered route sits on top
            // of the fixes it was drawn from.
            if (routeView.showsOriginal)
              for (final segment in rawSegments)
                if (segment.length >= 2)
                  Polyline(points: segment, strokeWidth: 5, color: Colors.red),
            if (routeView.showsFiltered)
              for (final segment in filteredSegments)
                if (segment.length >= 2)
                  Polyline(points: segment, strokeWidth: 3, color: Colors.blue),
          ],
        ),
        // Accuracy circle (only when not tracking)
        if (markerPoint != null && !isTracking && safeAccuracy > 0)
          CircleLayer(
            circles: [
              CircleMarker(
                point: markerPoint,
                radius: safeAccuracy,
                color: markerColor.withValues(alpha: 0.15),
                borderColor: markerColor.withValues(alpha: 0.5),
                borderStrokeWidth: 2,
              ),
            ],
          ),
        const SavedPlaceLayer(),
        if (markerPoint != null)
          MarkerLayer(
            markers: [
              Marker(
                point: markerPoint,
                width: 48,
                height: 48,
                child: bearingUpdates == null
                    ? _VehicleMarker(bearing: markerBearing)
                    : ValueListenableBuilder<double?>(
                        valueListenable: bearingUpdates,
                        builder: (context, bearing, _) =>
                            _VehicleMarker(bearing: bearing),
                      ),
              ),
            ],
          ),
      ],
    );
  }

  LatLng? _safeLatLng(LocationPoint? point) {
    if (point == null ||
        !FiniteValue.isFiniteNumber(point.latitude) ||
        !FiniteValue.isFiniteNumber(point.longitude)) {
      return null;
    }

    return LatLng(point.latitude, point.longitude);
  }
}

/// Where the user is, when which way they are facing is not yet known.
///
/// The familiar dot rather than a smaller arrow: a shape with no front cannot
/// be read as pointing anywhere, which is the point. It becomes the arrow the
/// moment a course is trustworthy — at a walking pace on foot, at road speed
/// in a car — and goes back to a dot at a standstill outside a recording.
class _VehicleMarker extends StatelessWidget {
  const _VehicleMarker({required this.bearing});

  final double? bearing;

  @override
  Widget build(BuildContext context) {
    final fill = MapContrastScope.vehicleMarkerColorOf(context);
    final outline = fill.computeLuminance() > 0.179
        ? Colors.black
        : Colors.white;
    final heading = bearing;
    if (heading != null && heading.isFinite) {
      return Transform.rotate(
        angle: MapOrientationController.toRadians(
          MapOrientationController.normalizeDegrees(heading),
        ),
        child: Icon(
          Icons.navigation_rounded,
          color: fill,
          size: 32,
          shadows: [
            for (final offset in const [
              Offset(-1, 0),
              Offset(1, 0),
              Offset(0, -1),
              Offset(0, 1),
            ])
              Shadow(color: outline, offset: offset),
          ],
        ),
      );
    }

    return Center(
      child: Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          color: fill,
          shape: BoxShape.circle,
          border: Border.all(color: outline, width: 3),
          boxShadow: const [
            BoxShadow(color: Color(0x33000000), blurRadius: 4, spreadRadius: 1),
          ],
        ),
      ),
    );
  }
}
