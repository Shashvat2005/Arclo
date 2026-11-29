import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_stats_card.dart';
import 'package:car_tracker/services/trip/trip_analyzer.dart';
import 'package:car_tracker/screens/trip_details/trip_map_screen.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_route_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/stub_tile_cache.dart';

LocationPoint point(double latMilliDegrees, int secondsOffset) {
  return LocationPoint(
    latitude: latMilliDegrees * 0.001,
    longitude: 0,
    altitude: 0,
    speed: 5,
    bearing: 0,
    accuracy: 5,
    timestamp: DateTime.utc(2026, 1, 1).add(Duration(seconds: secondsOffset)),
  );
}

final route = [for (var i = 0; i < 5; i++) point(i.toDouble(), i * 10)];

final analysis = const TripAnalyzer().analyze(
  trip: Trip(
    name: 'Morning commute',
    vehicleId: 1,
    startTime: DateTime.utc(2026, 1, 1),
    endTime: DateTime.utc(2026, 1, 1, 0, 0, 40),
    createdAt: DateTime.utc(2026, 1, 1),
    startLatitude: 0,
    startLongitude: 0,
  ),
  route: route,
);

void main() {
  // Lets a map actually build: the default provider now draws, and
  // flutter_map's tile cache asks path_provider for a directory.
  stubTileCache('trip_map_screen');

  group('TripMapScreen layout', () {
    testWidgets('map fills the entire body', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TripMapScreen(
            rawPoints: route,
            filteredPoints: route,
            layer: RouteLayer.filtered,
            title: 'Morning commute',
          ),
        ),
      );
      await tester.pump();

      final screenSize = tester.getSize(find.byType(Scaffold));
      final mapSize = tester.getSize(find.byType(FlutterMap));

      // Regression guard: an unpositioned overlay child once collapsed the
      // stack to the height of the controls, leaving the map a thin strip.
      expect(mapSize.height, screenSize.height);
      expect(mapSize.width, screenSize.width);
    });

    testWidgets('map still fills the body on a small screen', (tester) async {
      tester.view.physicalSize = const Size(750, 1334); // iPhone SE
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: TripMapScreen(
            rawPoints: route,
            filteredPoints: route,
            layer: RouteLayer.both,
          ),
        ),
      );
      await tester.pump();

      final screenSize = tester.getSize(find.byType(Scaffold));
      final mapSize = tester.getSize(find.byType(FlutterMap));

      expect(mapSize.height, screenSize.height);
      expect(mapSize.width, screenSize.width);
    });

    testWidgets('shows a close control and no placeholder text', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TripMapScreen(
            rawPoints: route,
            filteredPoints: route,
            layer: RouteLayer.filtered,
            title: 'Morning commute',
          ),
        ),
      );
      await tester.pump();

      expect(find.bySemanticsLabel('Close full-screen map'), findsOneWidget);
      expect(find.text('Morning commute'), findsOneWidget);
      expect(find.text('Test'), findsNothing);
      // The corner control replaced the separate back button.
      expect(find.byIcon(Icons.arrow_back_ios_new_rounded), findsNothing);
      expect(find.byIcon(Icons.close_fullscreen_rounded), findsOneWidget);
    });

    testWidgets('shows a single saved track without a layer selector', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TripMapScreen(
            rawPoints: route,
            filteredPoints: const [],
            layer: RouteLayer.raw,
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.bySemanticsLabel('Close full-screen map'), findsOneWidget);
      expect(find.text('Both'), findsNothing);
      expect(
        tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines,
        hasLength(1),
      );
    });
  });

  group('TripRouteMap corner control', () {
    testWidgets('embedded map exposes an expand action, not a fit action', (
      tester,
    ) async {
      var expanded = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TripRouteMap(
              rawPoints: route,
              filteredPoints: route,
              layer: RouteLayer.filtered,
              cornerAction: MapCornerAction(
                icon: Icons.crop_free_rounded,
                tooltip: 'Open full-screen map',
                semanticLabel: 'Open full-screen map',
                onPressed: () => expanded++,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.bySemanticsLabel('Open full-screen map'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Open full-screen map'));
      await tester.pump();

      expect(expanded, 1);
    });

    testWidgets('without onExpand the control keeps its fit-route action', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TripRouteMap(
              rawPoints: route,
              filteredPoints: route,
              layer: RouteLayer.filtered,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(
        find.bySemanticsLabel('Zoom to fit the whole route'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Open full-screen map'), findsNothing);
    });

    testWidgets('the map surface itself is not a button', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TripRouteMap(
              rawPoints: route,
              filteredPoints: route,
              layer: RouteLayer.filtered,
              cornerAction: MapCornerAction(
                icon: Icons.crop_free_rounded,
                tooltip: 'Open full-screen map',
                semanticLabel: 'Open full-screen map',
                onPressed: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // The whole map must not advertise itself as a tappable button.
      expect(
        find.bySemanticsLabel('Route map. Open full screen'),
        findsNothing,
      );
    });
  });

  group('full-screen framing and stats card', () {
    testWidgets('switches between saved tracks and frames visible points', (
      tester,
    ) async {
      final detour = point(9, 15);
      final original = [...route.take(2), detour, ...route.skip(2)];
      RouteLayer? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: TripMapScreen(
            rawPoints: original,
            filteredPoints: route,
            layer: RouteLayer.filtered,
            onLayerChanged: (layer) => selected = layer,
          ),
        ),
      );
      await tester.pump();

      final map = find.byType(TripRouteMap);
      final state = tester.state<TripRouteMapState>(map);
      bool detourIsVisible() =>
          state.mapController.camera.visibleBounds.contains(detour.latLng);

      expect(detourIsVisible(), isFalse);

      await tester.tap(find.text('Original'));
      await tester.pumpAndSettle();
      expect(selected, RouteLayer.raw);
      expect(detourIsVisible(), isTrue);
      expect(
        tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines,
        hasLength(1),
      );

      await tester.tap(find.text('Both'));
      await tester.pumpAndSettle();
      expect(selected, RouteLayer.both);
      expect(detourIsVisible(), isTrue);
      expect(
        tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines,
        hasLength(2),
      );
    });

    testWidgets('initial camera frames both the start and the end', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TripMapScreen(
            rawPoints: route,
            filteredPoints: route,
            layer: RouteLayer.filtered,
            analysis: analysis,
          ),
        ),
      );
      await tester.pump();

      final state = tester.state<TripRouteMapState>(find.byType(TripRouteMap));
      final visible = state.mapController.camera.visibleBounds;

      // The user must not have to press fit-route to see the whole trip.
      expect(visible.contains(route.first.latLng), isTrue);
      expect(visible.contains(route.last.latLng), isTrue);
      for (final p in route) {
        expect(visible.contains(p.latLng), isTrue);
      }
    });

    testWidgets('stats card starts collapsed and toggles on tap', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TripMapScreen(
            rawPoints: route,
            filteredPoints: route,
            layer: RouteLayer.filtered,
            analysis: analysis,
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(TripStatsCard), findsOneWidget);
      // Compact metrics are always visible.
      expect(find.text('Distance'), findsOneWidget);
      expect(find.text('Avg speed'), findsOneWidget);

      final collapsedHeight = tester.getSize(find.byType(TripStatsCard)).height;

      await tester.tap(find.byType(TripStatsCard));
      await tester.pumpAndSettle();

      final expandedHeight = tester.getSize(find.byType(TripStatsCard)).height;
      expect(expandedHeight, greaterThan(collapsedHeight));
      expect(find.text('Ascent'), findsOneWidget);
      expect(find.text('Stops'), findsOneWidget);

      await tester.tap(find.byType(TripStatsCard));
      await tester.pumpAndSettle();

      // The spring settles to within a fraction of a pixel of zero rather than
      // exactly zero, so compare with a tolerance.
      expect(
        tester.getSize(find.byType(TripStatsCard)).height,
        closeTo(collapsedHeight, 0.5),
      );
    });

    testWidgets('expanding the card does not resize the map', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TripMapScreen(
            rawPoints: route,
            filteredPoints: route,
            layer: RouteLayer.filtered,
            analysis: analysis,
          ),
        ),
      );
      await tester.pump();

      final before = tester.getSize(find.byType(FlutterMap));

      await tester.tap(find.byType(TripStatsCard));
      await tester.pumpAndSettle();

      expect(tester.getSize(find.byType(FlutterMap)), before);
    });

    testWidgets('no stats card when no analysis is supplied', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TripMapScreen(
            rawPoints: route,
            filteredPoints: route,
            layer: RouteLayer.filtered,
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(TripStatsCard), findsNothing);
    });

    testWidgets('card fits an iPhone SE without overflow', (tester) async {
      tester.view.physicalSize = const Size(750, 1334);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: TripMapScreen(
            rawPoints: route,
            filteredPoints: route,
            layer: RouteLayer.filtered,
            analysis: analysis,
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(TripStatsCard));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });
}
