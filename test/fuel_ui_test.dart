import 'package:car_tracker/models/fuel_entry.dart';
import 'package:car_tracker/models/odometer_reading.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/screens/vehicles/widgets/add_fuel_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const camry = Vehicle(
  id: 1,
  name: 'Toyota Camry',
  fuelPricePerLitre: 3.05,
  odometer: 42000,
);

Future<void> openSheet(
  WidgetTester tester, {
  Vehicle vehicle = camry,
  double? floor,
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () =>
                showAddFuelSheet(context, vehicle: vehicle, odometerFloor: floor),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// The sheet's numeric inputs, in layout order: odometer, litres, price.
List<TextField> inputs(WidgetTester tester) =>
    tester.widgetList<TextField>(find.byType(TextField)).toList();

void main() {
  group('add fuel sheet', () {
    testWidgets('shows every field', (tester) async {
      await openSheet(tester);

      expect(find.text('Add Fuel'), findsOneWidget);
      expect(find.text('Date'), findsOneWidget);
      expect(find.text('Odometer'), findsOneWidget);
      expect(find.text('Fuel added'), findsOneWidget);
      expect(find.text('Price per litre'), findsOneWidget);
      expect(find.text('Total cost'), findsOneWidget);
      expect(find.text('Full tank'), findsOneWidget);
    });

    testWidgets('seeds the price from the vehicle', (tester) async {
      await openSheet(tester);

      // Third input is the price; assert its value, since the hint shows the
      // same sample number.
      expect(inputs(tester)[2].controller!.text, '3.05');
    });

    testWidgets('full tank defaults on and toggles', (tester) async {
      await openSheet(tester);

      Switch fullTank() => tester.widget<Switch>(find.byType(Switch));
      expect(fullTank().value, isTrue);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(fullTank().value, isFalse);
    });

    testWidgets('the odometer floor is surfaced as guidance', (tester) async {
      await openSheet(tester, floor: 42000);

      expect(find.text('Must be at least 42000 km'), findsOneWidget);
    });

    testWidgets('inputs are leading aligned with real padding', (
      tester,
    ) async {
      await openSheet(tester);

      for (final field in inputs(tester)) {
        expect(field.textAlign, TextAlign.start);
        expect(field.decoration!.isDense, isFalse);
        final padding = field.decoration!.contentPadding as EdgeInsets;
        expect(padding.vertical, greaterThan(0));
      }
    });

    testWidgets('numeric keyboards on the numeric fields', (tester) async {
      await openSheet(tester);

      for (final field in inputs(tester)) {
        expect(
          field.keyboardType,
          const TextInputType.numberWithOptions(decimal: true),
        );
      }
    });
  });

  group('derived total', () {
    testWidgets('is unavailable until litres are entered', (tester) async {
      await openSheet(tester);

      // Price is seeded but litres are not, so there is nothing to multiply.
      expect(find.text('—'), findsOneWidget);
    });

    testWidgets('updates as litres change', (tester) async {
      await openSheet(tester);

      // Second field is litres.
      await tester.enterText(find.byType(TextField).at(1), '10');
      await tester.pumpAndSettle();

      expect(find.text('30.50'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(1), '20');
      await tester.pumpAndSettle();

      expect(find.text('61.00'), findsOneWidget);
    });

    testWidgets('updates as the price changes', (tester) async {
      await openSheet(tester);

      await tester.enterText(find.byType(TextField).at(1), '10');
      await tester.enterText(find.byType(TextField).at(2), '4');
      await tester.pumpAndSettle();

      expect(find.text('40.00'), findsOneWidget);
    });

    testWidgets('clears when the price is removed', (tester) async {
      await openSheet(tester);

      await tester.enterText(find.byType(TextField).at(1), '10');
      await tester.pumpAndSettle();
      expect(find.text('30.50'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(2), '');
      await tester.pumpAndSettle();

      // No price means no total, rather than a fabricated zero.
      expect(find.text('—'), findsOneWidget);
    });

    testWidgets('total is not an editable field', (tester) async {
      await openSheet(tester);

      // Three inputs only: odometer, litres, price. The total is derived.
      expect(inputs(tester), hasLength(3));
    });
  });

  group('layout', () {
    for (final scale in [1.0, 1.3, 1.8]) {
      testWidgets('no overflow at ${scale}x', (tester) async {
        await openSheet(tester, textScale: scale);

        expect(tester.takeException(), isNull);
        expect(find.text('Add Fuel'), findsOneWidget);
      });
    }

    testWidgets('cancel dismisses without saving', (tester) async {
      await openSheet(tester);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Add Fuel'), findsNothing);
    });
  });

  group('odometer source labels', () {
    test('sources read clearly in the history', () {
      expect(OdometerSource.manual.label, 'Manual');
      expect(OdometerSource.fuelFill.label, 'Fuel');
    });
  });

  group('fuel entry display values', () {
    test('a full tank is flagged', () {
      final entry = FuelEntry(
        vehicleId: 1,
        recordedAt: DateTime(2026, 8, 15),
        odometer: 43102,
        litres: 42.3,
        isFullTank: true,
      );
      expect(entry.isFullTank, isTrue);
    });

    test('an entry without a price shows no total', () {
      final entry = FuelEntry(
        vehicleId: 1,
        recordedAt: DateTime(2026, 8, 15),
        odometer: 43102,
        litres: 42.3,
      );
      expect(entry.effectiveTotalCost, isNull);
    });
  });
}
