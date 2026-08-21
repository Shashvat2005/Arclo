import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/screens/settings/widgets/tracking_section.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:car_tracker/services/travel_mode_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:car_tracker/services/tracking_settings_service.dart';

import 'support/test_database.dart';

late TravelModeService travel;

Future<void> pumpSettings(WidgetTester tester, {double scale = 1.0}) async {
  tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(child: TrackingSection(travel: travel)),
      ),
    ),
  );

  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await useIsolatedDatabase('travel_mode_settings');

    // Warmed here, outside the fake-async zone a widget test runs in: a read
    // started during initState would otherwise still be waiting on SQLite
    // when the test ends. This is what happens in the running app too, where
    // Home warms these at launch.
    await TrackingSettingsService.instance.loadStopThreshold();
    await TrackingSettingsService.instance.loadAccuracyMode();
  });

  setUp(() async {
    travel = TravelModeService.withStore(InMemorySettingsStore());
    await travel.load();
  });

  group('Default Travel Mode', () {
    testWidgets('is offered, and shows Car out of the box', (tester) async {
      await pumpSettings(tester);

      expect(find.text('Default Travel Mode'), findsOneWidget);
      expect(find.text('Car'), findsOneWidget);
    });

    testWidgets('explains that it is the default, not the current mode', (
      tester,
    ) async {
      await pumpSettings(tester);

      // The two controls are not the same control, and the user should not
      // have to discover that by finding them disagreeing.
      expect(find.textContaining('new session'), findsOneWidget);
      expect(find.textContaining('Home'), findsOneWidget);
    });

    testWidgets('offers all four, each saying what it does', (tester) async {
      await pumpSettings(tester);
      await tapAndSettle(tester, find.text('Default Travel Mode'));

      for (final mode in TravelMode.values) {
        expect(find.text(mode.label), findsWidgets, reason: mode.name);
        expect(find.text(mode.description), findsOneWidget, reason: mode.name);
      }
    });

    testWidgets('choosing one stores it', (tester) async {
      await pumpSettings(tester);
      await tapAndSettle(tester, find.text('Default Travel Mode'));
      await tapAndSettle(tester, find.text(TravelMode.cycling.label).last);

      expect(travel.defaultMode, TravelMode.cycling);
      expect(find.text('Cycling'), findsWidgets);
    });

    testWidgets('says so when Home is currently set to something else', (
      tester,
    ) async {
      travel.setCurrent(TravelMode.train);
      await pumpSettings(tester);

      expect(find.textContaining('Home is set to Train'), findsOneWidget);
    });

    testWidgets('the picker announces selection to a screen reader', (
      tester,
    ) async {
      await pumpSettings(tester);
      await tapAndSettle(tester, find.text('Default Travel Mode'));

      expect(
        find.bySemanticsLabel('Travel mode, Car, selected'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Travel mode, Train, not selected'),
        findsOneWidget,
      );
    });

    testWidgets('the existing tracking settings are still there', (
      tester,
    ) async {
      await pumpSettings(tester);

      // Adding a row must not have displaced the ones that were here.
      expect(find.text('Automatic Stops'), findsOneWidget);
      expect(find.text('Location Accuracy'), findsOneWidget);
    });

    for (final scale in [1.3, 2.0]) {
      testWidgets('no overflow at ${scale}x', (tester) async {
        await pumpSettings(tester, scale: scale);

        expect(tester.takeException(), isNull);
        expect(find.text('Default Travel Mode'), findsOneWidget);
      });
    }
  });
}
