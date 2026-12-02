import 'dart:math' as math;

import 'package:car_tracker/core/orientation/map_orientation.dart';
import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/providers/theme_provider.dart';
import 'package:car_tracker/screens/home/home_screen.dart';
import 'package:car_tracker/screens/home/widgets/compass_widget.dart';
import 'package:car_tracker/screens/home/widgets/home_map.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import 'support/stub_tile_cache.dart';
import 'support/test_database.dart';
import 'support/fake_platform_location.dart';

LocationPoint here({double bearing = 90}) => LocationPoint(
  latitude: 12.9,
  longitude: 77.5,
  altitude: 0,
  speed: 10,
  bearing: bearing,
  accuracy: 5,
  timestamp: DateTime.now(),
);

/// Where a widget's local +x axis ends up on screen, in degrees clockwise.
///
/// This is what the user actually sees, after every transform between the
/// widget and the window — which is the only way to prove the marker is not
/// being rotated twice.
double screenAngleOf(WidgetTester tester, Finder finder) {
  final transform = tester.renderObject(finder).getTransformTo(null);
  return MapOrientationController.normalizeDegrees(
    math.atan2(transform.storage[1], transform.storage[0]) * 180 / math.pi,
  );
}

Future<void> settle(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Lets a map actually build: the default provider now draws, and
  // flutter_map's tile cache asks path_provider for a directory.
  stubTileCache('map_navigation');

  testWidgets(
    'the vehicle and accuracy circle share automatic and custom colors',
    (tester) async {
      final settings = MapSettingsService.withStore(InMemorySettingsStore());
      await settings.load();
      await settings.setMapTilerKey('test-key');
      await settings.setKind(MapProviderKind.maptiler);
      final point = here();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MapContrastScope(
              settings: settings,
              child: HomeMap(
                mapController: MapController(),
                rawSegments: const [],
                filteredSegments: const [],
                currentPoint: point,
                initialLocation: point,
                accuracy: point.accuracy,
                markerBearing: 90,
              ),
            ),
          ),
        ),
      );

      Icon marker() =>
          tester.widget<Icon>(find.byIcon(Icons.navigation_rounded));
      void expectColor(Color color) {
        final circle = tester
            .widget<CircleLayer>(find.byType(CircleLayer))
            .circles
            .single;
        expect(marker().color, color);
        expect(circle.color, color.withValues(alpha: 0.15));
        expect(circle.borderColor, color.withValues(alpha: 0.5));
      }

      expectColor(AppMapColors.vehicleMarkerOnLight);
      await settings.setStyle(MapStyle.dark);
      await tester.pump();
      expectColor(AppMapColors.vehicleMarkerOnDark);

      await settings.setVehicleMarkerColor(const Color(0xFF111111));
      await tester.pump();
      expectColor(const Color(0xFF111111));
      expect(marker().shadows?.first.color, Colors.white);
      await settings.setVehicleMarkerColor(null);
      await tester.pump();
      expectColor(AppMapColors.vehicleMarkerOnDark);
    },
  );

  group('the camera convention, measured rather than assumed', () {
    late MapController controller;

    Future<void> pumpMap(
      WidgetTester tester, {
      required double markerBearing,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeMap(
              mapController: controller,
              rawSegments: const [],
              filteredSegments: const [],
              currentPoint: here(),
              initialLocation: here(),
              markerBearing: markerBearing,
            ),
          ),
        ),
      );
      await tester.pump();
    }

    setUp(() => controller = MapController());

    testWidgets('a marker turns with the map layer, not against it', (
      tester,
    ) async {
      await pumpMap(tester, markerBearing: 90);
      final icon = find.byIcon(Icons.navigation_rounded);

      // North-up camera: the marker shows its true bearing.
      expect(screenAngleOf(tester, icon), closeTo(90, 0.5));
    });

    testWidgets('the vehicle ends up upright once the camera is rotated', (
      tester,
    ) async {
      const bearing = 90.0;
      await pumpMap(tester, markerBearing: bearing);

      // Exactly what the controller asks for while following.
      controller.rotate(MapOrientationController.normalizeDegrees(-bearing));
      await tester.pump();

      expect(controller.camera.rotation, 270);
      expect(
        screenAngleOf(tester, find.byIcon(Icons.navigation_rounded)),
        closeTo(0, 0.5),
        reason: 'the car must point at the top of the screen',
      );
    });

    testWidgets('which holds for any bearing', (tester) async {
      for (final bearing in [0.0, 37.0, 180.0, 275.0, 359.0]) {
        await pumpMap(tester, markerBearing: bearing);
        controller.rotate(MapOrientationController.normalizeDegrees(-bearing));
        await tester.pump();

        final onScreen = screenAngleOf(
          tester,
          find.byIcon(Icons.navigation_rounded),
        );
        // Within half a degree of straight up, either side of the wrap.
        expect(
          math.min(onScreen, 360 - onScreen),
          lessThan(0.5),
          reason: 'bearing $bearing rendered at $onScreen',
        );
      }
    });
  });

  group('the map reports the user taking hold of it', () {
    testWidgets('a drag counts, and a programmatic move does not', (
      tester,
    ) async {
      final controller = MapController();
      var userMoves = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeMap(
              mapController: controller,
              rawSegments: const [],
              filteredSegments: const [],
              currentPoint: here(),
              initialLocation: here(),
              onUserMovedMap: () => userMoves++,
            ),
          ),
        ),
      );
      await tester.pump();

      // Following the vehicle: the app moves the camera itself.
      controller.move(const LatLng(12.95, 77.55), controller.camera.zoom);
      await tester.pump();
      expect(userMoves, 0, reason: 'the app following must not stop following');

      await tester.drag(find.byType(FlutterMap), const Offset(-120, -80));
      await tester.pump();
      expect(userMoves, greaterThan(0));
    });
  });

  group('the compass is the recentre control', () {
    testWidgets('it says so while following, and offers to recentre when not', (
      tester,
    ) async {
      Future<void> pumpCompass({required bool following}) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CompassWidget(
                heading: 90,
                isFollowing: following,
                onTap: () {},
              ),
            ),
          ),
        );
        await tester.pump();
      }

      await pumpCompass(following: true);
      expect(
        find.bySemanticsLabel(RegExp('Map is following your vehicle')),
        findsOneWidget,
      );

      await pumpCompass(following: false);
      expect(
        find.bySemanticsLabel(RegExp('Recentre map on your vehicle')),
        findsOneWidget,
      );
    });

    testWidgets('nothing about it reads as a link toggle any more', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: CompassWidget(heading: 90, onTap: () {})),
        ),
      );
      await tester.pump();

      expect(
        find.bySemanticsLabel(RegExp('link', caseSensitive: false)),
        findsNothing,
      );

      // A toggle would announce itself as one; a recentre button must not.
      final semantics = tester.widget<Semantics>(
        find
            .descendant(
              of: find.byType(CompassWidget),
              matching: find.byType(Semantics),
            )
            .first,
      );
      expect(semantics.properties.toggled, isNull);
      expect(semantics.properties.button, isTrue);
    });

    testWidgets('tapping it asks for a recentre', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: CompassWidget(heading: 12, onTap: () => taps++)),
        ),
      );

      await tester.tap(find.byType(CompassWidget));
      expect(taps, 1);
    });

    testWidgets('the dial stays fully opaque in both states', (tester) async {
      // The old build faded the dial to show it was linked. Nothing is linked
      // now, so nothing should be dimmed.
      for (final following in [true, false]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CompassWidget(
                heading: 90,
                isFollowing: following,
                onTap: () {},
              ),
            ),
          ),
        );
        await tester.pump();

        final fades = tester.widgetList<AnimatedOpacity>(
          find.descendant(
            of: find.byType(CompassWidget),
            matching: find.byType(AnimatedOpacity),
          ),
        );
        expect(fades.where((f) => f.opacity < 1), isEmpty);
      }
    });
  });

  group('Home: panning and recentring', () {
    late FakeGeolocator geolocator;

    setUpAll(() async {
      // Home reads its tracking settings from SQLite on the way up.
      await useIsolatedDatabase('map_navigation');
      stubCompassChannel();
    });

    setUp(() {
      geolocator = FakeGeolocator();
      GeolocatorPlatform.instance = geolocator;
    });

    tearDown(() => geolocator.close());

    Future<void> pumpHome(WidgetTester tester) async {
      // Home schedules real SQLite reads while mounting and after its first frame.
      await tester.runAsync(() async {
        await tester.pumpWidget(
          ChangeNotifierProvider(
            create: (_) => ThemeProvider(),
            child: const MaterialApp(home: Scaffold(body: HomeScreen())),
          ),
        );
        await TripService.instance.interruptedTrips();
      });
      await settle(tester);
    }

    /// The camera Home is actually driving.
    MapCamera cameraOf(WidgetTester tester) =>
        tester.widget<HomeMap>(find.byType(HomeMap)).mapController.camera;

    testWidgets(
      'a confirmed turn animates the marker and follow camera together',
      (tester) async {
        final trackingSettings = TrackingSettingsService.instance;
        final recorder = TripService.instance;
        addTearDown(() async {
          if (recorder.isRecording) await recorder.discardCurrentTrip();
          await trackingSettings.applyPreset(TrackingPreset.car);
        });
        await tester.runAsync(
          () => trackingSettings.applyPreset(TrackingPreset.walk),
        );
        await pumpHome(tester);
        await tester.runAsync(() async {
          final vehicleId = await VehicleService.instance.createVehicle(
            const Vehicle(name: 'Walking heading test'),
          );
          await recorder.startTrip(
            name: 'Walk',
            startPoint: here(),
            vehicleId: vehicleId!,
          );
        });
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );

        double displayedHeading() => tester
            .widget<HomeMap>(find.byType(HomeMap))
            .markerBearingUpdates!
            .value!;

        Future<void> emitFix(Position position) async {
          // The subscription was opened during the real async mount.
          await tester.runAsync(() async {
            geolocator.emit(position);
            await Future<void>.delayed(Duration.zero);
          });
        }

        final at = DateTime.now();
        await emitFix(fix(speed: 1.4, heading: 350, at: at));
        await tester.pumpAndSettle();
        expect(displayedHeading(), closeTo(350, 0.01));
        expect(cameraOf(tester).rotation, closeTo(10, 0.01));

        await emitFix(
          fix(speed: 1.4, heading: 35, at: at.add(const Duration(seconds: 1))),
        );
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        final partialTurn = MapOrientationController.angleDelta(
          350,
          displayedHeading(),
        );
        expect(partialTurn, greaterThan(0));
        expect(partialTurn, lessThan(45));
        expect(
          MapOrientationController.angleDelta(
            displayedHeading(),
            -cameraOf(tester).rotation,
          ),
          closeTo(0, 0.01),
        );
        await tester.pumpAndSettle();
        expect(displayedHeading(), closeTo(35, 0.01));
      },
    );

    testWidgets('recentring really does move the camera', (tester) async {
      await pumpHome(tester);

      final start = cameraOf(tester).center;

      await tester.drag(find.byType(FlutterMap), const Offset(-150, -100));
      await settle(tester);

      final panned = cameraOf(tester).center;
      expect(panned, isNot(start));

      await tester.tap(find.bySemanticsLabel(RegExp('Recentre map')));
      await settle(tester);

      // A regression guard with teeth. Home holds its camera calls behind a
      // "the map has laid out" flag, because MapController.camera throws
      // before the first frame. If that flag is never set, the screen still
      // builds, every other test still passes, and recentring and rotation
      // silently do nothing for good.
      expect(
        cameraOf(tester).center.latitude,
        closeTo(start.latitude, 1e-6),
        reason: 'the camera never came back, so the readiness guard is stuck',
      );
      expect(cameraOf(tester).center.longitude, closeTo(start.longitude, 1e-6));
    });

    testWidgets('Home follows the vehicle until the user drags the map', (
      tester,
    ) async {
      await pumpHome(tester);

      expect(
        find.bySemanticsLabel(RegExp('Map is following your vehicle')),
        findsOneWidget,
      );

      await tester.drag(find.byType(FlutterMap), const Offset(-150, -100));
      await settle(tester);

      expect(
        find.bySemanticsLabel(RegExp('Recentre map on your vehicle')),
        findsOneWidget,
        reason: 'panning away must release the camera',
      );
    });

    testWidgets('tapping the compass takes following back', (tester) async {
      await pumpHome(tester);

      await tester.drag(find.byType(FlutterMap), const Offset(-150, -100));
      await settle(tester);

      await tester.tap(
        find.bySemanticsLabel(RegExp('Recentre map on your vehicle')),
      );
      await settle(tester);

      expect(
        find.bySemanticsLabel(RegExp('Map is following your vehicle')),
        findsOneWidget,
      );
    });

    testWidgets('there is exactly one recentre control on the map', (
      tester,
    ) async {
      await pumpHome(tester);

      // The compass dial moved to its own tab in 2C; what remains is a single
      // recentre control, which announces itself as following while it is.
      expect(find.byType(CompassWidget), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp('Map is following your vehicle')),
        findsOneWidget,
      );
    });

    testWidgets('map gestures and compass updates leave tracking alone', (
      tester,
    ) async {
      await pumpHome(tester);

      // Not recording, so the proof here is narrower than the lifecycle
      // tests': interacting with the map must neither open a second location
      // stream nor tear down the idle one that keeps the marker current.
      final before = geolocator.streamRequests;

      await tester.drag(find.byType(FlutterMap), const Offset(-80, -40));
      await settle(tester);
      await tester.tap(
        find.bySemanticsLabel(RegExp('Recentre map on your vehicle')),
      );
      await settle(tester);

      expect(geolocator.streamRequests, before);
      expect(geolocator.activeListeners, 1);
      expect(find.byType(HomeScreen), findsOneWidget);
    });
  });
}
