import 'package:car_tracker/screens/home/widgets/home_bottom_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Guards the Home stats card against the shell extraction into
/// ExpandableStatsCard: the content and tap-to-expand behaviour must be
/// unchanged.
Widget card({bool isDark = false, double scale = 1}) {
  return MaterialApp(
    theme: isDark ? ThemeData.dark() : ThemeData.light(),
    builder: (context, child) => MediaQuery.withClampedTextScaling(
      minScaleFactor: scale,
      maxScaleFactor: scale,
      child: child!,
    ),
    home: Scaffold(
      backgroundColor: Colors.grey,
      body: Center(
        child: SingleChildScrollView(
          child: HomeBottomCard(
            isDark: isDark,
            status: 'Tracking',
            gpsAccuracy: '4 m',
            altitude: '18 m',
            coordinates: '25.2048, 55.2708',
            currentSpeed: 12.5,
            tripDuration: const Duration(minutes: 12, seconds: 30),
            tripDistance: 4200,
            bearing: 90,
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('shows the compact metrics when collapsed', (tester) async {
    await tester.pumpWidget(card());

    expect(find.text('Speed'), findsOneWidget);
    expect(find.text('Status'), findsOneWidget);
    expect(find.text('Duration'), findsOneWidget);
    expect(find.text('Distance'), findsOneWidget);
    expect(find.text('Bearing'), findsOneWidget);

    expect(find.text('45.0 km/h'), findsOneWidget);
    expect(find.text('4.2 km'), findsOneWidget);
    expect(find.text('12:30'), findsOneWidget);
  });

  testWidgets('tapping expands to reveal the detail metrics', (tester) async {
    await tester.pumpWidget(card());

    final collapsed = tester.getSize(find.byType(HomeBottomCard)).height;

    await tester.tap(find.byType(HomeBottomCard));
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.byType(HomeBottomCard)).height,
      greaterThan(collapsed),
    );
    expect(find.text('Accuracy'), findsOneWidget);
    expect(find.text('Elevation'), findsOneWidget);
    expect(find.text('Coordinates'), findsOneWidget);
    expect(find.text('25.2048, 55.2708'), findsOneWidget);
  });

  testWidgets('tapping again collapses it', (tester) async {
    await tester.pumpWidget(card());

    final collapsed = tester.getSize(find.byType(HomeBottomCard)).height;

    await tester.tap(find.byType(HomeBottomCard));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(HomeBottomCard));
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.byType(HomeBottomCard)).height,
      closeTo(collapsed, 0.5),
    );
  });

  testWidgets('expanded metrics fit a narrow display with large text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 700);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(card(isDark: true, scale: 2));
    await tester.tap(find.byType(HomeBottomCard));
    await tester.pumpAndSettle();

    expect(find.text('Coordinates'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders in dark mode without error', (tester) async {
    await tester.pumpWidget(card(isDark: true));
    await tester.tap(find.byType(HomeBottomCard));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
