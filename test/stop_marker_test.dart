import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/recorded_stop.dart';
import 'package:car_tracker/models/trip_analysis.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_route_map.dart';
import 'package:car_tracker/services/trip/stop_detector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'support/stub_tile_cache.dart';

final DateTime t0 = DateTime.utc(2026, 8, 17, 10, 0, 0);

LocationPoint routePoint(int second, double north) => LocationPoint(
  latitude: north / 111190.0,
  longitude: 0,
  altitude: 10,
  speed: 12,
  bearing: 0,
  accuracy: 5,
  timestamp: t0.add(Duration(seconds: second)),
);

TripStop stop({
  required int startSecond,
  required int endSecond,
  double north = 100,
  int? id = 1,
}) {
  return TripStop(
    id: id,
    start: t0.add(Duration(seconds: startSecond)),
    end: t0.add(Duration(seconds: endSecond)),
    position: LatLng(north / 111190.0, 0),
    horizontalAccuracy: 6,
    averageAccuracy: 9,
    sampleCount: 14,
  );
}

Future<void> pumpMap(
  WidgetTester tester, {
  required List<TripStop> stops,
  List<LocationPoint>? route,
}) async {
  final points = route ?? [for (var i = 0; i < 6; i++) routePoint(i, i * 40.0)];

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: TripRouteMap(
          rawPoints: points,
          filteredPoints: points,
          layer: RouteLayer.filtered,
          stops: stops,
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  // Lets a map actually build: the default provider now draws, and
  // flutter_map's tile cache asks path_provider for a directory.
  stubTileCache('stop_marker');

  group('confirmed stops are pinned', () {
    testWidgets('one stop puts one numbered pin on the route', (tester) async {
      await pumpMap(tester, stops: [stop(startSecond: 60, endSecond: 300)]);

      expect(
        find.bySemanticsLabel(RegExp('Stop 1, .*Show details')),
        findsOneWidget,
      );
    });

    testWidgets('no stops means no pins', (tester) async {
      await pumpMap(tester, stops: const []);

      expect(find.bySemanticsLabel(RegExp('^Stop ')), findsNothing);
    });

    testWidgets('several stops render independently and in order', (
      tester,
    ) async {
      await pumpMap(
        tester,
        stops: [
          stop(startSecond: 60, endSecond: 300, north: 40, id: 1),
          stop(startSecond: 400, endSecond: 700, north: 120, id: 2),
          stop(startSecond: 800, endSecond: 1000, north: 200, id: 3),
        ],
      );

      for (final index in [1, 2, 3]) {
        expect(
          find.bySemanticsLabel(RegExp('Stop $index, ')),
          findsOneWidget,
          reason: 'stop $index',
        );
      }
    });

    testWidgets('the pin sits at the stop position, not at a route point', (
      tester,
    ) async {
      // A stop 25 m off the route line: the detector's best-accuracy fix, not
      // anything recomputed from the polyline.
      const offRoute = LatLng(0.0009, 0.0002);
      await pumpMap(
        tester,
        stops: [
          TripStop(
            id: 7,
            start: t0,
            end: t0.add(const Duration(minutes: 5)),
            position: offRoute,
          ),
        ],
      );

      // The stops layer is added before the endpoint layer.
      final layer = tester.widget<MarkerLayer>(find.byType(MarkerLayer).first);
      expect(layer.markers.single.point, offRoute);
    });
  });

  group('a pin opens the same detail the list opens', () {
    testWidgets('tapping shows the stop sheet with its figures', (
      tester,
    ) async {
      await pumpMap(tester, stops: [stop(startSecond: 60, endSecond: 360)]);

      await tester.tap(find.bySemanticsLabel(RegExp('Stop 1, ')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // The detail sheet the Stops section uses, carrying this stop's own
      // recorded numbers.
      expect(find.textContaining('5m'), findsWidgets);
      expect(find.textContaining('14'), findsWidgets);
    });
  });

  group('stops come from the detector, never from the map', () {
    test('a candidate below the threshold produces no stop at all', () {
      final detector = StopDetector(
        tripId: 1,
        minimumStopDuration: const Duration(minutes: 2),
      );

      LocationPoint still(int second) => LocationPoint(
        latitude: 0,
        longitude: 0,
        altitude: 10,
        speed: 0,
        bearing: -1,
        accuracy: 5,
        timestamp: t0.add(Duration(seconds: second)),
      );

      // Stationary for a minute: a candidate, never confirmed.
      for (var i = 0; i < 60; i += 5) {
        expect(detector.observe(still(i)), isNull);
      }
      expect(detector.hasCandidate, isTrue);
      expect(detector.hasOpenStop, isFalse);

      // Moving off discards it, so nothing is ever persisted to be pinned.
      final resumed = detector.observe(
        LocationPoint(
          latitude: 0.001,
          longitude: 0,
          altitude: 10,
          speed: 12,
          bearing: 0,
          accuracy: 5,
          timestamp: t0.add(const Duration(seconds: 65)),
        ),
      );

      expect(resumed, isNull);
      expect(detector.hasOpenStop, isFalse);
    });

    test('a recorded stop keeps the detector\'s best position', () {
      final recorded = RecordedStop(
        tripId: 1,
        startTime: t0,
        endTime: t0.add(const Duration(minutes: 4)),
        latitude: 12.9,
        longitude: 77.5,
        horizontalAccuracy: 4,
        averageAccuracy: 11,
        sampleCount: 23,
      );

      final converted = TripStop.fromRecorded(recorded);

      expect(converted.position, const LatLng(12.9, 77.5));
      expect(converted.horizontalAccuracy, 4);
      expect(converted.sampleCount, 23);
      expect(converted.duration, const Duration(minutes: 4));
    });
  });

  group('legacy trips', () {
    testWidgets('a trip with no stops and no accuracy data still draws', (
      tester,
    ) async {
      // Derived stops carry no accuracy or sample count.
      await pumpMap(
        tester,
        stops: [
          TripStop(
            start: t0,
            end: t0.add(const Duration(minutes: 3)),
            position: const LatLng(0.0005, 0),
          ),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel(RegExp('Stop 1, ')), findsOneWidget);
    });

    testWidgets('an empty route with a stop does not crash', (tester) async {
      await pumpMap(
        tester,
        route: const [],
        stops: [stop(startSecond: 0, endSecond: 120)],
      );

      expect(tester.takeException(), isNull);
    });
  });
}
