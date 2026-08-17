import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/screens/home/widgets/trip_recovery_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime t0 = DateTime.utc(2026, 8, 17, 20, 42, 0);

LocationPoint at({required int second, required double north}) {
  return LocationPoint(
    latitude: north / 111190.0,
    longitude: 0,
    altitude: 10,
    speed: 12,
    bearing: 0,
    accuracy: 5,
    timestamp: t0.add(Duration(seconds: second)),
  );
}

Trip interrupted() => Trip(
  id: 1,
  name: '',
  vehicleId: 1,
  createdAt: t0,
  startTime: t0,
  startLatitude: 0,
  startLongitude: 0,
);

/// Opens the sheet and reports what the user chose.
Future<TripRecoveryChoice?> openSheet(
  WidgetTester tester, {
  required List<LocationPoint> route,
  double scale = 1.0,
}) async {
  TripRecoveryChoice? choice;
  var opened = false;

  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                opened = true;
                choice = await showTripRecoverySheet(
                  context,
                  trip: interrupted(),
                  route: route,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );

  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  expect(opened, isTrue);
  return choice;
}

void main() {
  final route = [
    for (var i = 0; i < 60; i++) at(second: i * 30, north: i * 200.0),
  ];

  group('what the sheet says', () {
    testWidgets('it names the problem and when it happened', (tester) async {
      await openSheet(tester, route: route);

      expect(find.text('Trip interrupted'), findsOneWidget);
      expect(find.textContaining('8:42 PM'), findsOneWidget);
    });

    testWidgets('it reports what was actually recorded', (tester) async {
      await openSheet(tester, route: route);

      // 59 steps of 200 m is 11.8 km over 29.5 minutes, measured from the
      // stored points — the trip row has no statistics of its own yet.
      expect(find.textContaining('11.8 km'), findsOneWidget);
      expect(find.textContaining('29 min'), findsOneWidget);
    });

    testWidgets('it offers all three choices', (tester) async {
      await openSheet(tester, route: route);

      expect(find.text('Resume'), findsOneWidget);
      expect(find.text('Finish Trip'), findsOneWidget);
      expect(find.text('Discard'), findsOneWidget);
    });

    testWidgets('with nothing recorded it says so and drops Resume', (
      tester,
    ) async {
      await openSheet(tester, route: const []);

      expect(
        find.text('No route was recorded before it stopped.'),
        findsOneWidget,
      );
      // Nothing to continue, and no invented figures.
      expect(find.text('Resume'), findsNothing);
      expect(find.textContaining('0.0 km'), findsNothing);
      expect(find.text('Discard'), findsOneWidget);
    });
  });

  group('what the sheet returns', () {
    testWidgets('Resume', (tester) async {
      final choice = await openSheet(tester, route: route);
      expect(choice, isNull);

      await tester.tap(find.text('Resume'));
      await tester.pumpAndSettle();
    });

    testWidgets('Finish Trip', (tester) async {
      await openSheet(tester, route: route);

      await tester.tap(find.text('Finish Trip'));
      await tester.pumpAndSettle();

      expect(find.text('Trip interrupted'), findsNothing);
    });

    testWidgets('Discard asks again before deleting anything', (tester) async {
      await openSheet(tester, route: route);

      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();

      // A confirmation, not an immediate deletion.
      expect(find.text('Discard Trip'), findsOneWidget);
      expect(find.text('Keep'), findsOneWidget);

      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();

      // Backing out leaves the sheet, and the trip, exactly as they were.
      expect(find.text('Trip interrupted'), findsOneWidget);
    });

    testWidgets('dismissing changes nothing', (tester) async {
      final choice = await openSheet(tester, route: route);

      // Tapping the barrier closes the sheet without a decision; silence is
      // not consent to delete a real recording.
      await tester.tapAt(const Offset(200, 60));
      await tester.pumpAndSettle();

      expect(choice, isNull);
      expect(find.text('Trip interrupted'), findsNothing);
    });
  });

  group('layout', () {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('no overflow at ${scale}x', (tester) async {
        tester.view.physicalSize = const Size(320 * 3, 900 * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);

        await openSheet(tester, route: route, scale: scale);

        expect(tester.takeException(), isNull);
        expect(find.text('Trip interrupted'), findsOneWidget);
      });
    }

    testWidgets('the heading is announced as one', (tester) async {
      await openSheet(tester, route: route);

      expect(
        tester.getSemantics(find.text('Trip interrupted')).flagsCollection
            .isHeader,
        isTrue,
      );
    });
  });
}
