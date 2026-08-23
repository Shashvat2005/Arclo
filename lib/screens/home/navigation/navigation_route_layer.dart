import 'package:car_tracker/core/navigation/navigation_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// Draws the *planned* route.
///
/// Deliberately its own layer, and deliberately not mixed with the recorded
/// GPS track. They are different claims: one is where a routing engine says
/// to go, the other is where the vehicle actually went. Drawing them as one
/// line would make a wrong turn look like a route change, and would make it
/// impossible to see the deviation that caused a reroute.
///
/// The planned line stays exactly as the router drew it until a reroute
/// replaces it — a driver who leaves the route sees their track diverge from
/// the plan, which is the truth of what happened.
class NavigationRouteLayer extends StatelessWidget {
  const NavigationRouteLayer({
    super.key,
    required this.session,
    this.plannedColor = const Color(0xFF2563EB),
    this.alternativeColor = const Color(0xFF94A3B8),
  });

  final NavigationSession session;

  final Color plannedColor;
  final Color alternativeColor;

  @override
  Widget build(BuildContext context) {
    final layers = _layers();
    if (layers.isEmpty) return const SizedBox.shrink();

    // A Stack rather than returning the list, so this can be dropped into
    // FlutterMap's children as a single entry.
    return Stack(children: layers);
  }

  List<Widget> _layers() {
    if (!session.showsRoute) return const [];

    final selected = session.route;
    if (selected == null) return const [];

    final unselected = [
      for (var i = 0; i < session.routes.length; i++)
        if (i != session.selectedRouteIndex) session.routes[i],
    ];

    return [
      PolylineLayer(
        polylines: [
          // The routes not taken, underneath and muted. Only ever shown in
          // preview: during navigation there is one route.
          if (!session.isActive)
            for (final route in unselected)
              Polyline(
                points: route.geometry,
                strokeWidth: 5,
                color: alternativeColor.withValues(alpha: 0.7),
              ),

          // A casing under the route so it stays legible over a busy or dark
          // basemap without needing the map's colours to be known.
          Polyline(
            points: selected.geometry,
            strokeWidth: 11,
            color: Colors.black.withValues(alpha: 0.28),
          ),
          Polyline(
            points: selected.geometry,
            strokeWidth: 7,
            color: plannedColor,
          ),
        ],
      ),
      MarkerLayer(
        markers: [
          if (session.destination != null)
            Marker(
              point: session.destination!.coordinate,
              width: 40,
              height: 40,
              alignment: Alignment.topCenter,
              child: const _DestinationPin(),
            ),
        ],
      ),
    ];
  }
}

class _DestinationPin extends StatelessWidget {
  const _DestinationPin();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Destination',
      child: const Icon(
        Icons.place_rounded,
        size: 38,
        color: Color(0xFFDC2626),
        shadows: [Shadow(color: Colors.black38, blurRadius: 6)],
      ),
    );
  }
}

/// The pin shown while the user is picking a point on the map.
class DestinationPreviewMarker extends StatelessWidget {
  const DestinationPreviewMarker({super.key, required this.point});

  final LatLng point;

  @override
  Widget build(BuildContext context) {
    return MarkerLayer(
      markers: [
        Marker(
          point: point,
          width: 40,
          height: 40,
          alignment: Alignment.topCenter,
          child: Semantics(
            label: 'Chosen point',
            child: const Icon(
              Icons.place_outlined,
              size: 38,
              color: Color(0xFF2563EB),
              shadows: [Shadow(color: Colors.black38, blurRadius: 6)],
            ),
          ),
        ),
      ],
    );
  }
}
