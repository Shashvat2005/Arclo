import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/trip_analysis.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/screens/vehicles/vehicle_details_screen.dart';
import 'package:car_tracker/services/vehicle/vehicle_analyzer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const camry = Vehicle(
  id: 1,
  name: 'Toyota Camry',
  make: 'Toyota',
  model: 'Camry',
  modelYear: 2024,
  fuelType: FuelType.petrol,
  transmission: Transmission.automatic,
  driveType: DriveType.fwd,
  odometer: 42381,
);

Trip trip({
  double distance = 100000,
  double moving = 3600,
  double? maxSpeed,
  double? maxElevation,
}) {
  return Trip(
    name: 'Trip',
    vehicleId: 1,
    createdAt: DateTime.utc(2026, 1, 1),
    startLatitude: 0,
    startLongitude: 0,
    totalDistance: distance,
    movingDuration: moving,
    maxSpeed: maxSpeed,
    maxElevation: maxElevation,
  );
}

/// Statistics are always supplied here, so the screen renders without a
/// database and never aggregates during build.
VehicleAnalysis analysisFor(Vehicle vehicle, List<Trip> trips) {
  return const VehicleAnalyzer().analyze(vehicle: vehicle, trips: trips);
}

Future<void> pumpDetails(
  WidgetTester tester, {
  required Vehicle vehicle,
  required List<Trip> trips,
  double textScale = 1.0,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: child!,
      ),
      home: VehicleDetailsScreen(
        vehicle: vehicle,
        analysis: analysisFor(vehicle, trips),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('lifetime statistics', () {
    testWidgets('are visible on the page', (tester) async {
      await pumpDetails(
        tester,
        vehicle: camry,
        trips: [
          trip(distance: 10000, moving: 600),
          trip(distance: 30000, moving: 1200),
        ],
      );

      expect(find.text('LIFETIME STATISTICS'), findsOneWidget);
      // 40 km total across 2 trips.
      expect(find.text('40.0'), findsOneWidget);
      expect(find.text('DISTANCE'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('Trips'), findsOneWidget);
      expect(find.text('Driving time'), findsOneWidget);
      expect(find.text('Average trip'), findsOneWidget);
      expect(find.text('Average speed'), findsOneWidget);
    });

    testWidgets('a zero-trip vehicle shows an intentional empty state', (
      tester,
    ) async {
      await pumpDetails(tester, vehicle: camry, trips: const []);

      expect(
        find.text('No trips recorded yet for this vehicle.'),
        findsOneWidget,
      );
      // Real zeros, not NaN or Infinity from dividing by no trips.
      expect(find.text('0'), findsNWidgets(2));
      expect(find.textContaining('NaN'), findsNothing);
      expect(find.textContaining('Infinity'), findsNothing);
    });

    testWidgets('records appear once trips exist', (tester) async {
      await pumpDetails(
        tester,
        vehicle: camry,
        trips: [trip(distance: 50000, maxSpeed: 35, maxElevation: 3412)],
      );

      expect(find.text('RECORDS'), findsOneWidget);
      expect(find.text('Longest trip'), findsOneWidget);
      expect(find.text('Top speed'), findsOneWidget);
      expect(find.text('Highest elevation'), findsOneWidget);
      // 35 m/s is 126 km/h; speeds at or above 100 drop the decimal.
      expect(find.text('126'), findsOneWidget);
      expect(find.text('3412'), findsOneWidget);
    });

    testWidgets('missing records show a dash rather than a zero', (
      tester,
    ) async {
      await pumpDetails(tester, vehicle: camry, trips: [trip()]);

      // No trip reported a max speed or elevation.
      expect(find.text('—'), findsNWidgets(2));
    });
  });

  group('fuel and provenance', () {
    testWidgets('estimates are shown and tagged EST', (tester) async {
      const configured = Vehicle(
        id: 1,
        name: 'Camry',
        fuelEconomy: 8.2,
        fuelPricePerLitre: 3,
      );

      await pumpDetails(
        tester,
        vehicle: configured,
        trips: [trip(distance: 100000)],
      );

      expect(find.text('Configured economy'), findsOneWidget);
      expect(find.text('Fuel consumed'), findsOneWidget);
      expect(find.text('Fuel cost'), findsOneWidget);
      // Estimated values must never read as measured.
      expect(find.text('EST'), findsNWidgets(2));
    });

    testWidgets('unavailable when economy is not configured', (tester) async {
      await pumpDetails(tester, vehicle: camry, trips: [trip()]);

      expect(
        find.textContaining('Fuel economy not configured'),
        findsOneWidget,
      );
      expect(find.text('Fuel consumed'), findsNothing);
      expect(find.text('EST'), findsNothing);
    });

    testWidgets('electric vehicles show no litre estimates', (tester) async {
      const ev = Vehicle(
        id: 1,
        name: 'EV',
        fuelType: FuelType.electric,
        fuelEconomy: 8.2,
        fuelPricePerLitre: 3,
      );

      await pumpDetails(tester, vehicle: ev, trips: [trip()]);

      expect(find.textContaining('electric'), findsOneWidget);
      expect(find.text('Fuel consumed'), findsNothing);
      expect(find.text('EST'), findsNothing);
    });

    testWidgets('calculated statistics carry the CALC tag', (tester) async {
      await pumpDetails(tester, vehicle: camry, trips: [trip()]);

      expect(find.text('CALC'), findsWidgets);
    });
  });

  group('vehicle information', () {
    testWidgets('shows specifications and odometer', (tester) async {
      // Tall viewport so the whole page lays out without scrolling.
      tester.view.physicalSize = const Size(800, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await pumpDetails(tester, vehicle: camry, trips: [trip()]);

      // DetailMetricRow renders its value as Text.rich, so assert on the
      // labels, which are plain Text.
      expect(find.text('VEHICLE INFORMATION'), findsOneWidget);
      expect(find.text('Fuel type'), findsOneWidget);
      expect(find.text('Transmission'), findsOneWidget);
      expect(find.text('Drive'), findsOneWidget);
      expect(find.text('Odometer'), findsOneWidget);
    });

    testWidgets('an edit affordance is present', (tester) async {
      await pumpDetails(tester, vehicle: camry, trips: const []);

      expect(find.bySemanticsLabel('Edit vehicle'), findsOneWidget);
    });
  });

  group('text scaling', () {
    for (final scale in [1.0, 1.3, 1.5, 1.8]) {
      testWidgets('renders without overflow at ${scale}x', (tester) async {
        tester.view.physicalSize = const Size(1170, 2532);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);

        await pumpDetails(
          tester,
          vehicle: camry,
          trips: [trip(maxSpeed: 35, maxElevation: 900)],
          textScale: scale,
        );

        expect(tester.takeException(), isNull);
        expect(find.text('LIFETIME STATISTICS'), findsOneWidget);
      });
    }
  });
}
