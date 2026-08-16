import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:car_tracker/design/widgets.dart';

import 'support/painted_alpha.dart';

void main() {
  group('SpringButton', () {
    testWidgets('renders with correct label', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SpringButton(
              label: 'Test Button',
              onPressed: () {},
            ),
          ),
        ),
      );

      expect(find.text('Test Button'), findsOneWidget);
    });

    testWidgets('shows loading state', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SpringButton(
              label: 'Test',
              onPressed: () {},
              isLoading: true,
            ),
          ),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('respects disabled state', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SpringButton(
              label: 'Test',
              onPressed: () {},
              enabled: false,
            ),
          ),
        ),
      );

      final button = tester.widget<SpringButton>(find.byType(SpringButton));
      expect(button.enabled, false);
    });

    testWidgets('renders leading and trailing icons', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SpringButton(
              label: 'Test',
              onPressed: () {},
              leadingIcon: const Icon(Icons.add),
              trailingIcon: const Icon(Icons.arrow_forward),
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.add), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward), findsOneWidget);
    });

    testWidgets('applies variant styles', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                SpringButton(label: 'Primary', onPressed: () {}, variant: SpringButtonVariant.primary),
                SpringButton(label: 'Secondary', onPressed: () {}, variant: SpringButtonVariant.secondary),
                SpringButton(label: 'Destructive', onPressed: () {}, variant: SpringButtonVariant.destructive),
                SpringButton(label: 'Subtle', onPressed: () {}, variant: SpringButtonVariant.subtle),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(SpringButton), findsNWidgets(4));
    });
  });

  group('SpringIconButton', () {
    testWidgets('renders icon', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SpringIconButton(
              icon: const Icon(Icons.home),
              onPressed: () {},
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.home), findsOneWidget);
    });

    testWidgets('shows tooltip', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SpringIconButton(
              icon: const Icon(Icons.settings),
              onPressed: () {},
              tooltip: 'Settings',
            ),
          ),
        ),
      );

      expect(find.byType(Tooltip), findsOneWidget);
    });

    testWidgets('respects selected state', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SpringIconButton(
              icon: const Icon(Icons.favorite),
              onPressed: () {},
              selected: true,
            ),
          ),
        ),
      );

      final button = tester.widget<SpringIconButton>(find.byType(SpringIconButton));
      expect(button.selected, true);
    });

    testWidgets('respects disabled state', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SpringIconButton(
              icon: const Icon(Icons.delete),
              onPressed: () {},
              enabled: false,
            ),
          ),
        ),
      );

      final button = tester.widget<SpringIconButton>(find.byType(SpringIconButton));
      expect(button.enabled, false);
    });
  });

  group('TranslucentSurface', () {
    testWidgets('renders child', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TranslucentSurface(
              child: const Text('Content'),
            ),
          ),
        ),
      );

      expect(find.text('Content'), findsOneWidget);
    });

    testWidgets('applies material variants', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                TranslucentSurface(material: TranslucentMaterial.thin, child: const Text('Thin')),
                TranslucentSurface(material: TranslucentMaterial.regular, child: const Text('Regular')),
                TranslucentSurface(material: TranslucentMaterial.thick, child: const Text('Thick')),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(TranslucentSurface), findsNWidgets(3));
    });

    testWidgets('applies custom border radius', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TranslucentSurface(
              borderRadius: BorderRadius.circular(8),
              child: const Text('Custom Radius'),
            ),
          ),
        ),
      );

      expect(find.text('Custom Radius'), findsOneWidget);
    });

    testWidgets('can hide border and highlight', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TranslucentSurface(
              showBorder: false,
              showInnerHighlight: false,
              child: const Text('No Border'),
            ),
          ),
        ),
      );

      expect(find.text('No Border'), findsOneWidget);
    });
  });

  group('LiveStat', () {
    testWidgets('renders value, unit, and label', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LiveStat(
              value: '120',
              unit: 'km/h',
              label: 'Speed',
            ),
          ),
        ),
      );

      expect(find.text('120'), findsOneWidget);
      expect(find.text('km/h'), findsOneWidget);
      expect(find.text('Speed'), findsOneWidget);
    });

    testWidgets('shows trend indicator', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LiveStat(
              value: '100',
              label: 'Distance',
              trend: LiveStatTrend.up,
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.trending_up_rounded), findsOneWidget);
    });

    testWidgets('applies variants', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                LiveStat(value: '1', label: 'Primary', variant: LiveStatVariant.primary),
                LiveStat(value: '2', label: 'Secondary', variant: LiveStatVariant.secondary),
                LiveStat(value: '3', label: 'Compact', variant: LiveStatVariant.compact),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(LiveStat), findsNWidgets(3));
    });

    testWidgets('highlights primary variant when isHighlight', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LiveStat(
              value: '120',
              label: 'Speed',
              variant: LiveStatVariant.primary,
              isHighlight: true,
            ),
          ),
        ),
      );

      expect(find.text('120'), findsOneWidget);
    });

    testWidgets('paints the value, not just lays it out', (tester) async {
      // Being in the tree is not the same as being on screen: the value used
      // to sit under an Opacity that rested at zero, so find.text passed
      // while the number was invisible.
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: LiveStat(value: '120', unit: 'km/h', label: 'Speed'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(paintedAlpha(tester, '120'), 1.0);
    });

    testWidgets('a changed value ends up visible again', (tester) async {
      Widget stat(String value) => MaterialApp(
        home: Scaffold(body: LiveStat(value: value, label: 'Speed')),
      );

      await tester.pumpWidget(stat('120'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(stat('130'));
      await tester.pumpAndSettle();

      expect(find.text('130'), findsOneWidget);
      expect(find.text('120'), findsNothing);
      expect(paintedAlpha(tester, '130'), 1.0);
    });

    testWidgets('a value interrupted mid-swap still settles visible', (
      tester,
    ) async {
      Widget stat(String value) => MaterialApp(
        home: Scaffold(body: LiveStat(value: value, label: 'Speed')),
      );

      await tester.pumpWidget(stat('120'));
      await tester.pumpAndSettle();

      // Second change lands while the first is still fading.
      await tester.pumpWidget(stat('130'));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpWidget(stat('140'));
      await tester.pumpAndSettle();

      expect(find.text('140'), findsOneWidget);
      expect(paintedAlpha(tester, '140'), 1.0);
    });

    testWidgets('reduce motion shows the value without animating', (
      tester,
    ) async {
      Widget stat(String value) => MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(body: LiveStat(value: value, label: 'Speed')),
        ),
      );

      await tester.pumpWidget(stat('120'));
      expect(paintedAlpha(tester, '120'), 1.0);

      await tester.pumpWidget(stat('130'));
      await tester.pump();

      expect(find.text('130'), findsOneWidget);
      expect(paintedAlpha(tester, '130'), 1.0);
    });
  });

  group('MapFloatButton', () {
    testWidgets('renders icon', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MapFloatButton(
              icon: const Icon(Icons.my_location),
              onPressed: () {},
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.my_location), findsOneWidget);
    });

    testWidgets('shows tooltip', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MapFloatButton(
              icon: const Icon(Icons.layers),
              onPressed: () {},
              tooltip: 'Layers',
            ),
          ),
        ),
      );

      expect(find.byType(Tooltip), findsOneWidget);
    });

    testWidgets('respects active state', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MapFloatButton(
              icon: const Icon(Icons.navigation),
              onPressed: () {},
              isActive: true,
            ),
          ),
        ),
      );

      final button = tester.widget<MapFloatButton>(find.byType(MapFloatButton));
      expect(button.isActive, true);
    });

    testWidgets('respects disabled state', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MapFloatButton(
              icon: const Icon(Icons.zoom_in),
              onPressed: () {},
              enabled: false,
            ),
          ),
        ),
      );

      final button = tester.widget<MapFloatButton>(find.byType(MapFloatButton));
      expect(button.enabled, false);
    });
  });
}