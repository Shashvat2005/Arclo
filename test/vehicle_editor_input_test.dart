import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/screens/vehicles/vehicle_editor_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const camry = Vehicle(
  id: 1,
  name: 'Toyota Camry',
  fuelEconomy: 8.2,
  fuelPricePerLitre: 3,
  tankCapacity: 50,
  odometer: 42381,
);

Future<void> pumpEditor(
  WidgetTester tester, {
  Vehicle? vehicle,
  double textScale = 1.0,
  Size size = const Size(1170, 2532),
  double pixelRatio = 3.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = pixelRatio;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: child!,
      ),
      home: VehicleEditorScreen(vehicle: vehicle),
    ),
  );
  await tester.pumpAndSettle();
}

/// All the editor's text inputs, in layout order.
Iterable<TextField> fieldsOf(WidgetTester tester) =>
    tester.widgetList<TextField>(find.byType(TextField));

void main() {
  group('text alignment', () {
    testWidgets('every field is leading aligned, not trailing', (
      tester,
    ) async {
      await pumpEditor(tester, vehicle: camry);

      final fields = fieldsOf(tester).toList();
      expect(fields, isNotEmpty);

      for (final field in fields) {
        // TextAlign.end put the caret against the right edge.
        expect(field.textAlign, TextAlign.start);
      }
    });

    testWidgets('text is vertically centred in the field', (tester) async {
      await pumpEditor(tester, vehicle: camry);

      for (final field in fieldsOf(tester)) {
        expect(field.textAlignVertical, TextAlignVertical.center);
      }
    });

    testWidgets('fields have real content padding, not zero', (tester) async {
      await pumpEditor(tester, vehicle: camry);

      for (final field in fieldsOf(tester)) {
        final padding =
            field.decoration!.contentPadding as EdgeInsets?;
        expect(padding, isNotNull);
        expect(padding!.vertical, greaterThan(0));
        expect(padding.horizontal, greaterThan(0));
        // isDense collapsed the row to a single line of text.
        expect(field.decoration!.isDense, isFalse);
      }
    });

    testWidgets('all fields share one padding, so hints line up', (
      tester,
    ) async {
      await pumpEditor(tester, vehicle: camry);

      final paddings = fieldsOf(tester)
          .map((f) => f.decoration!.contentPadding)
          .toSet();

      // A single distinct value means consistent leading alignment.
      expect(paddings, hasLength(1));
    });
  });

  group('field sizing', () {
    testWidgets('rows are comfortably tall', (tester) async {
      await pumpEditor(tester, vehicle: camry);

      final heights = tester
          .widgetList<TextField>(find.byType(TextField))
          .map((f) => f.decoration!.constraints?.minHeight)
          .toSet();

      expect(heights, hasLength(1));
      expect(heights.first, greaterThanOrEqualTo(40));
    });

    testWidgets('the name field renders at a usable height', (tester) async {
      await pumpEditor(tester, vehicle: camry);

      final box = tester.getSize(find.byType(TextField).first);
      expect(box.height, greaterThanOrEqualTo(40));
    });

    testWidgets('fields grow with text scale rather than clipping', (
      tester,
    ) async {
      await pumpEditor(tester, vehicle: camry);
      final normal = tester.getSize(find.byType(TextField).first).height;

      await pumpEditor(tester, vehicle: camry, textScale: 1.8);
      final scaled = tester.getSize(find.byType(TextField).first).height;

      expect(scaled, greaterThan(normal));
    });
  });

  group('keyboards', () {
    testWidgets('numeric fields request a numeric keyboard', (tester) async {
      await pumpEditor(tester, vehicle: camry);

      final year = tester.widget<TextField>(
        find.ancestor(
          of: find.text('2021'),
          matching: find.byType(TextField),
        ).first,
      );
      expect(year.keyboardType, TextInputType.number);
    });
  });

  group('layout at text scale', () {
    for (final scale in [1.0, 1.3, 1.5, 1.8]) {
      testWidgets('no overflow at ${scale}x', (tester) async {
        await pumpEditor(tester, vehicle: camry, textScale: scale);

        expect(tester.takeException(), isNull);
        expect(find.text('Edit Vehicle'), findsOneWidget);

        // Scroll the whole form to exercise every section's layout.
        await tester.drag(find.byType(ListView), const Offset(0, -1200));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('sections', () {
    testWidgets('the fuel section fields are all present', (tester) async {
      await pumpEditor(tester, vehicle: camry);

      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();

      expect(find.text('Fuel economy'), findsOneWidget);
      expect(find.text('Tank capacity'), findsOneWidget);
      expect(find.text('Fuel price'), findsOneWidget);
      expect(find.text('Economy unit'), findsOneWidget);
    });
  });
}
