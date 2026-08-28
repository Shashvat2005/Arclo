import 'package:car_tracker/core/navigation/navigation_availability.dart';
import 'package:car_tracker/core/orientation/map_orientation.dart';
import 'package:car_tracker/enums/navigation_page.dart';
import 'package:car_tracker/providers/theme_provider.dart';
import 'package:car_tracker/screens/compass/compass_screen.dart';
import 'package:car_tracker/screens/home/home_mode.dart';
import 'package:car_tracker/screens/home/home_screen.dart';
import 'package:car_tracker/screens/home/widgets/compass_widget.dart';
import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/screens/home/widgets/home_mode_selector.dart';
import 'package:car_tracker/screens/home/navigation/navigation_search.dart';
import 'package:car_tracker/screens/home/widgets/travel_mode_selector.dart';
import 'package:car_tracker/screens/main_navigation_screen.dart';
import 'package:car_tracker/screens/settings/settings_screen.dart';
import 'package:car_tracker/screens/trip_history/trip_history_screen.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import 'support/fake_platform_location.dart';
import 'support/stub_tile_cache.dart';
import 'support/test_database.dart';

Future<void> settle(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Switches tab and lets the destination's own database reads finish.
///
/// Trips and Settings both load from SQLite when they appear, which a pumped
/// fake clock never advances.
Future<void> goTo(
  WidgetTester tester,
  MainNavigationScope scope,
  NavigationPage page,
) async {
  // The destination cannot be built inside runAsync — that forbids pumping —
  // so it is built first, then given a real moment for the SQLite reads its
  // initState started.
  scope.goTo(page);
  await settle(tester);

  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeGeolocator geolocator;

  setUpAll(() async {
    await useIsolatedDatabase('home_modes');
    stubCompassChannel();
    stubTileCache('home_modes');

    // Warmed here, outside the fake-async zone a widget test runs in: a
    // settings read started during initState would otherwise still be waiting
    // on SQLite when the test ends.
    await MapSettingsService.instance.load();
    await TrackingSettingsService.instance.loadStopThreshold();
    await TrackingSettingsService.instance.loadAccuracyMode();
  });

  setUp(() {
    geolocator = FakeGeolocator();
    GeolocatorPlatform.instance = geolocator;
  });

  tearDown(() => geolocator.close());

  Future<void> pumpHome(WidgetTester tester, {double width = 390}) async {
    tester.view.physicalSize = Size(width * 3, 900 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    // Home reads tracking settings and checks for interrupted trips on the
    // way up. Real SQLite does not advance under the fake clock a widget test
    // runs on, so the build happens inside runAsync.
    await tester.runAsync(() async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: HomeScreen())),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await settle(tester);
  }

  Future<void> pumpShell(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => ThemeProvider(),
          child: const MaterialApp(home: MainNavigationScreen()),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await settle(tester);
  }

  /// The V1.0 shipping state: one mode, and no way to reach the other.
  ///
  /// Kept as its own group rather than folded into the ones below, because
  /// the two things being asserted are different. This group proves the
  /// freeze; the groups that follow prove the frozen implementation still
  /// works, and turn it on to do so.
  group('Navigation is frozen out of V1.0', () {
    test('Tracker is the only selectable mode', () {
      expect(HomeMode.selectable, [HomeMode.tracker]);
      expect(HomeMode.hasChoice, isFalse);
      // Retained, not deleted: the implementation behind it is still here.
      expect(HomeMode.values, contains(HomeMode.navigation));
    });

    testWidgets('Home shows no mode selector at all', (tester) async {
      await pumpHome(tester);

      // Not an empty or disabled segment — nothing. A one-option segmented
      // control is a dead button dressed as a choice.
      expect(find.byType(HomeModeSelector), findsNothing);
      expect(find.text('Navigation'), findsNothing);
      expect(find.text('Tracker'), findsNothing);
    });

    testWidgets('what Tracker offers is all still there', (tester) async {
      await pumpHome(tester);

      expect(find.byType(TravelModeSelector), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Start drive tracking')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('Map is following your vehicle')),
        findsOneWidget,
      );
    });

    testWidgets('no navigation surface is reachable', (tester) async {
      await pumpHome(tester);

      expect(find.byType(NavigationSearchField), findsNothing);
      expect(find.text('Search destination'), findsNothing);
    });

    testWidgets('the freeze survives a tab round trip', (tester) async {
      await pumpShell(tester);
      final scope = MainNavigationScope.maybeOf(
        tester.element(find.byType(HomeScreen)),
      )!;

      await goTo(tester, scope, NavigationPage.trips);
      await goTo(tester, scope, NavigationPage.home);

      expect(find.byType(HomeModeSelector), findsNothing);
      expect(find.byType(TravelModeSelector), findsOneWidget);
    });
  });

  group('Home offers two modes, once Navigation is unfrozen', () {
    setUp(NavigationAvailability.enableForTesting);
    tearDown(NavigationAvailability.reset);

    testWidgets('Tracker is where it starts', (tester) async {
      await pumpHome(tester);

      expect(find.byType(HomeModeSelector), findsOneWidget);
      expect(find.text('Tracker'), findsOneWidget);
      expect(find.text('Navigation'), findsOneWidget);
      // The recorder's control is present, because Tracker is selected.
      expect(
        find.bySemanticsLabel(RegExp('Start drive tracking')),
        findsOneWidget,
      );
    });

    testWidgets('Navigation drops the start control, not the map', (
      tester,
    ) async {
      await pumpHome(tester);

      await tester.tap(find.text('Navigation'));
      await settle(tester);

      // Nothing to begin recording from a driving view.
      expect(
        find.bySemanticsLabel(RegExp('Start drive tracking')),
        findsNothing,
      );
      // Still the same map, still following.
      expect(
        find.bySemanticsLabel(RegExp('Map is following your vehicle')),
        findsOneWidget,
      );
    });

    testWidgets('switching modes touches no recording', (tester) async {
      await pumpHome(tester);

      final wasRecording = TripService.instance.isRecording;
      final streamsBefore = geolocator.streamRequests;

      await tester.tap(find.text('Navigation'));
      await settle(tester);
      await tester.tap(find.text('Tracker'));
      await settle(tester);

      expect(TripService.instance.isRecording, wasRecording);
      // The decisive one: a mode is a presentation choice, and must not open
      // a location stream or a trip behind the user's back.
      expect(geolocator.streamRequests, streamsBefore);
      // Home keeps one stream open so the marker stays where the user is.
      // What must not happen is a *second* one, which is what the unchanged
      // request count above rules out.
      expect(geolocator.activeListeners, 1);
    });

    testWidgets('the mode selector reads as a mutually exclusive choice', (
      tester,
    ) async {
      await pumpHome(tester);

      final segment = tester
          .widgetList<Semantics>(find.byType(Semantics))
          .firstWhere((s) => s.properties.label == 'Tracker');

      expect(segment.properties.selected, isTrue);
      expect(segment.properties.inMutuallyExclusiveGroup, isTrue);
    });

    testWidgets('no compass dial is left on the map', (tester) async {
      await pumpHome(tester);

      // The dial moved to its own tab; what stays behind is a recentre
      // control, which is a different promise.
      expect(find.byType(CompassWidget), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp('Map is following your vehicle')),
        findsOneWidget,
      );
    });

    for (final width in [320.0, 430.0]) {
      testWidgets('the selector fits a ${width.toInt()}pt screen', (
        tester,
      ) async {
        await pumpHome(tester, width: width);

        expect(tester.takeException(), isNull);
        expect(find.text('Tracker'), findsOneWidget);
      });
    }
  });

  group('the orientation policy behind the modes', () {
    test('tracker without a trip follows the phone', () {
      final controller = MapOrientationController()..updateCompass(90);

      expect(controller.useMode, MapUseMode.tracker);
      expect(controller.source, OrientationSource.compass);
      expect(controller.headingUp, 90);
    });

    test('navigation prefers the direction of travel when there is one', () {
      final controller = MapOrientationController()
        ..setUseMode(MapUseMode.navigation)
        ..updateCompass(180);

      // Standing still: nothing better than the phone.
      expect(controller.source, OrientationSource.compass);

      for (var i = 0; i < 30; i++) {
        controller.updateMovement(
          bearingDegrees: 90,
          speed: 15,
          at: DateTime.now(),
        );
      }

      expect(controller.source, OrientationSource.movement);
      expect(controller.headingUp, closeTo(90, 0.001));
    });

    test('a recording is course-up in either mode', () {
      for (final mode in MapUseMode.values) {
        final controller = MapOrientationController()
          ..setUseMode(mode)
          ..updateCompass(270)
          ..setTracking(true);

        for (var i = 0; i < 30; i++) {
          controller.updateMovement(
            bearingDegrees: 45,
            speed: 15,
            at: DateTime.now(),
          );
        }

        expect(controller.source, OrientationSource.movement, reason: '$mode');
        expect(controller.headingUp, closeTo(45, 0.001), reason: '$mode');
      }
    });

    test('panning releases the camera in either mode', () {
      for (final mode in MapUseMode.values) {
        final controller = MapOrientationController()
          ..setUseMode(mode)
          ..updateCompass(90)
          ..stopFollowing();

        expect(controller.source, OrientationSource.manual, reason: '$mode');
        expect(controller.mapRotation, isNull, reason: '$mode');

        controller.recenter();
        expect(controller.isFollowing, isTrue, reason: '$mode');
        expect(controller.mapRotation, isNotNull, reason: '$mode');
      }
    });

    test('changing mode does not disturb following or the trip', () {
      final controller = MapOrientationController()
        ..setTracking(true)
        ..stopFollowing();

      controller.setUseMode(MapUseMode.navigation);

      expect(controller.isTracking, isTrue);
      expect(controller.isFollowing, isFalse);
    });

    test('the marker stays upright in navigation too', () {
      final controller = MapOrientationController()
        ..setUseMode(MapUseMode.navigation);

      for (final bearing in [0.0, 90.0, 180.0, 270.0, 137.0]) {
        for (var i = 0; i < 40; i++) {
          controller.updateMovement(
            bearingDegrees: bearing,
            speed: 15,
            at: DateTime.now(),
          );
        }

        final onScreen = MapOrientationController.normalizeDegrees(
          controller.markerBearing! + controller.mapRotation!,
        );
        expect(
          onScreen < 0.5 || onScreen > 359.5,
          isTrue,
          reason: 'bearing $bearing rendered at $onScreen',
        );
      }
    });
  });

  group('the navigation shell', () {
    testWidgets('has a Compass destination alongside the others', (
      tester,
    ) async {
      await pumpShell(tester);

      for (final label in ['Home', 'Compass', 'Trips', 'Settings']) {
        expect(find.text(label), findsWidgets, reason: label);
      }
    });

    testWidgets('every destination still opens', (tester) async {
      await pumpShell(tester);

      final scope = MainNavigationScope.maybeOf(
        tester.element(find.byType(HomeScreen)),
      )!;

      await goTo(tester, scope, NavigationPage.compass);
      expect(find.byType(CompassScreen), findsOneWidget);

      await goTo(tester, scope, NavigationPage.trips);
      expect(find.byType(TripHistoryScreen), findsOneWidget);

      await goTo(tester, scope, NavigationPage.settings);
      expect(find.byType(SettingsScreen), findsOneWidget);

      await goTo(tester, scope, NavigationPage.home);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('Home survives a trip to the Compass tab', (tester) async {
      await pumpShell(tester);

      final home = tester.state(find.byType(HomeScreen));

      await goTo(
        tester,
        MainNavigationScope.maybeOf(tester.element(find.byType(HomeScreen)))!,
        NavigationPage.compass,
      );

      // Keep-alive still holds: the recording lives on this State.
      expect(
        identical(
          tester.state(find.byType(HomeScreen, skipOffstage: false)),
          home,
        ),
        isTrue,
      );
    });

    testWidgets('the page order matches the enum', (tester) async {
      expect(NavigationPage.values, [
        NavigationPage.home,
        NavigationPage.compass,
        NavigationPage.trips,
        NavigationPage.settings,
      ]);
      expect(NavigationPage.compass.index, 1);
    });

    testWidgets('four destinations fit a narrow phone', (tester) async {
      tester.view.physicalSize = const Size(320 * 3, 900 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await pumpShell(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('Compass'), findsWidgets);
    });
  });

  group('Home offers a travel mode as well as a map mode', () {
    // The map-mode half of this group only exists with Navigation enabled;
    // the travel-mode half is V1.0 behaviour either way.
    setUp(NavigationAvailability.enableForTesting);
    tearDown(NavigationAvailability.reset);

    testWidgets('both selectors are on the map, and independent', (
      tester,
    ) async {
      await pumpShell(tester);

      expect(find.byType(HomeModeSelector), findsOneWidget);
      expect(find.byType(TravelModeSelector), findsOneWidget);

      // Neither constrains the other: all eight combinations are meaningful.
      expect(
        tester.widget<TravelModeSelector>(find.byType(TravelModeSelector)).mode,
        TravelMode.car,
      );
    });

    testWidgets('the travel mode can be changed while idle', (tester) async {
      await pumpShell(tester);

      final selector = tester.widget<TravelModeSelector>(
        find.byType(TravelModeSelector),
      );
      expect(selector.enabled, isTrue);

      await tester.tap(find.text(TravelMode.cycling.shortLabel));
      await settle(tester);

      expect(
        tester.widget<TravelModeSelector>(find.byType(TravelModeSelector)).mode,
        TravelMode.cycling,
      );
    });

    testWidgets('changing travel mode opens no GPS stream', (tester) async {
      await pumpShell(tester);
      final before = geolocator.streamRequests;

      await tester.tap(find.text(TravelMode.walking.shortLabel));
      await settle(tester);

      // Same rule as the Tracker/Navigation selector: choosing how you are
      // travelling is not the same as starting to record it. The idle stream
      // that keeps the marker current is already open and stays as it is —
      // no new request, and still no trip.
      expect(geolocator.streamRequests, before);
      expect(TripService.instance.isRecording, isFalse);
    });

    testWidgets('switching to Navigation leaves the travel mode alone', (
      tester,
    ) async {
      await pumpShell(tester);

      await tester.tap(find.text(TravelMode.train.shortLabel));
      await settle(tester);

      await tester.tap(find.text(HomeMode.navigation.label));
      await settle(tester);

      // Navigation shows a destination field where the travel selector was —
      // the mode still applies, since it is what routes are planned for, but
      // it is not a control to offer over a map the driver is following.
      expect(find.byType(TravelModeSelector), findsNothing);

      // The choice survives the round trip, which is what this test is about.
      await tester.tap(find.text(HomeMode.tracker.label));
      await settle(tester);

      expect(
        tester.widget<TravelModeSelector>(find.byType(TravelModeSelector)).mode,
        TravelMode.train,
      );
    });

    testWidgets('Navigation offers a destination search instead', (
      tester,
    ) async {
      await pumpShell(tester);

      await tester.tap(find.text(HomeMode.navigation.label));
      await settle(tester);

      expect(find.byType(NavigationSearchField), findsOneWidget);
      expect(find.text('Search destination'), findsOneWidget);
    });
  });
}
