import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/screens/home/widgets/vehicle/vehicle_select_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const daily = Vehicle(
  id: 1,
  name: 'Fortuner',
  make: 'Toyota',
  model: 'Fortuner',
  modelYear: 2021,
  fuelEconomy: 11.5,
  isDefault: true,
);

const second = Vehicle(id: 2, name: 'City', make: 'Honda', model: 'City');

/// Opens the selector and records what it returned.
class _Harness extends StatefulWidget {
  const _Harness({required this.vehicles, this.initialSelection});

  final List<Vehicle> vehicles;
  final Vehicle? initialSelection;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  Vehicle? result;
  bool completed = false;
  int opens = 0;

  Future<void> _open() async {
    opens++;
    final selected = await showVehicleSelector(
      context,
      vehicles: widget.vehicles,
      initialSelection: widget.initialSelection,
    );
    setState(() {
      result = selected;
      completed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ElevatedButton(onPressed: _open, child: const Text('Start Trip')),
            Text('completed: $completed'),
            Text('result: ${result?.name ?? 'none'}'),
          ],
        ),
      ),
    );
  }
}

Future<_HarnessState> openSelector(
  WidgetTester tester, {
  required List<Vehicle> vehicles,
  Vehicle? initialSelection,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: _Harness(vehicles: vehicles, initialSelection: initialSelection),
    ),
  );
  await tester.tap(find.text('Start Trip'));
  await tester.pumpAndSettle();

  return tester.state<_HarnessState>(find.byType(_Harness));
}

void main() {
  group('cancellation', () {
    testWidgets('a Cancel action is always present', (tester) async {
      await openSelector(tester, vehicles: const [daily, second]);

      // The old dialog only showed Cancel when there were no vehicles, which
      // trapped the user in the common case.
      expect(find.text('Cancel'), findsOneWidget);
    });

    testWidgets('Cancel dismisses and returns no vehicle', (tester) async {
      final state = await openSelector(
        tester,
        vehicles: const [daily, second],
      );

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Select Vehicle'), findsNothing);
      expect(state.completed, isTrue);
      // Null is what tells Home not to start a trip.
      expect(state.result, isNull);
    });

    testWidgets('tapping the barrier also cancels', (tester) async {
      final state = await openSelector(tester, vehicles: const [daily]);

      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      expect(state.completed, isTrue);
      expect(state.result, isNull);
    });

    testWidgets('Cancel works when there are no vehicles at all', (
      tester,
    ) async {
      final state = await openSelector(tester, vehicles: const []);

      expect(find.text('No vehicles yet'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(state.result, isNull);
    });

    testWidgets('cancelling does not re-open or leave the sheet mounted', (
      tester,
    ) async {
      final state = await openSelector(tester, vehicles: const [daily]);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(state.opens, 1);
      expect(find.text('Start'), findsNothing);
    });
  });

  group('default vehicle', () {
    testWidgets('the default is marked and pre-selected', (tester) async {
      await openSelector(
        tester,
        vehicles: const [daily, second],
        initialSelection: daily,
      );

      expect(find.text('DEFAULT'), findsOneWidget);
      // Pre-selected: exactly one row shows the selected check.
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    });

    testWidgets('the default is picked even without an explicit suggestion', (
      tester,
    ) async {
      final state = await openSelector(
        tester,
        vehicles: const [daily, second],
      );

      // Start is immediately usable and returns the default.
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();

      expect(state.result?.id, daily.id);
    });

    testWidgets('a single vehicle is pre-selected even with no default', (
      tester,
    ) async {
      final state = await openSelector(tester, vehicles: const [second]);

      expect(find.text('DEFAULT'), findsNothing);

      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();

      expect(state.result?.id, second.id);
    });

    testWidgets('with several vehicles and no default, Start waits', (
      tester,
    ) async {
      const a = Vehicle(id: 1, name: 'A');
      const b = Vehicle(id: 2, name: 'B');

      final state = await openSelector(tester, vehicles: const [a, b]);

      // Nothing is pre-selected, so Start is disabled and the sheet stays open.
      expect(find.byIcon(Icons.check_circle_rounded), findsNothing);

      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();

      expect(state.completed, isFalse);
      expect(find.text('Select Vehicle'), findsOneWidget);
    });
  });

  group('selection', () {
    testWidgets('the user can change the vehicle before starting', (
      tester,
    ) async {
      final state = await openSelector(
        tester,
        vehicles: const [daily, second],
        initialSelection: daily,
      );

      await tester.tap(find.text('City'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();

      // The changed choice is what comes back, not the default.
      expect(state.result?.id, second.id);
    });

    testWidgets('Start returns the selected vehicle', (tester) async {
      final state = await openSelector(
        tester,
        vehicles: const [daily],
        initialSelection: daily,
      );

      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();

      expect(state.result?.id, daily.id);
    });

    testWidgets('rows show make, model and configured economy', (
      tester,
    ) async {
      await openSelector(tester, vehicles: const [daily]);

      expect(find.textContaining('2021 Toyota Fortuner'), findsOneWidget);
      expect(find.textContaining('11.5 L/100 km'), findsOneWidget);
    });

    testWidgets('an Add Vehicle affordance is offered', (tester) async {
      await openSelector(tester, vehicles: const [daily]);

      expect(find.bySemanticsLabel('Add a new vehicle'), findsOneWidget);
    });
  });

  group('layout', () {
    testWidgets('renders on a small screen without overflow', (tester) async {
      tester.view.physicalSize = const Size(750, 1334);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      await openSelector(tester, vehicles: const [daily, second]);

      expect(tester.takeException(), isNull);
      expect(find.text('Cancel'), findsOneWidget);
    });
  });
}
