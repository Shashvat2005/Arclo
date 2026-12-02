import 'dart:io';
import 'dart:ui' as ui;

import 'package:car_tracker/core/location/route_view.dart';
import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/database/database_helper.dart';
import 'package:car_tracker/design/app_theme.dart';
import 'package:car_tracker/design/glass_accessibility.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/widgets/liquid_glass_surface.dart';
import 'package:car_tracker/design/widgets/value_wheel.dart';
import 'package:car_tracker/main.dart' as app;
import 'package:car_tracker/screens/compass/compass_screen.dart';
import 'package:car_tracker/screens/home/widgets/home_map.dart';
import 'package:car_tracker/screens/home/widgets/route_view_selector.dart';
import 'package:car_tracker/screens/settings/app_storage_screen.dart';
import 'package:car_tracker/screens/settings/offline/offline_maps_screen.dart';
import 'package:car_tracker/screens/settings/search/settings_search_screen.dart';
import 'package:car_tracker/screens/settings/settings_screen.dart';
import 'package:car_tracker/screens/settings/widgets/tracking_section.dart';
import 'package:car_tracker/screens/settings/widgets/tracking_tuning_screen.dart';
import 'package:car_tracker/screens/trip_details/trip_details_screen.dart';
import 'package:car_tracker/screens/trip_details/trip_map_screen.dart';
import 'package:car_tracker/screens/trip_history/trip_history_screen.dart';
import 'package:car_tracker/screens/vehicles/vehicle_details_screen.dart';
import 'package:car_tracker/screens/vehicles/vehicle_editor_screen.dart';
import 'package:car_tracker/services/import/trip_import_service.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:car_tracker/services/vehicle/fuel_service.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../test/support/fake_platform_location.dart';

Future<void> waitFor(WidgetTester tester, Finder finder) async {
  for (var frame = 0; frame < 100; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
  }
  expect(finder, findsWidgets);
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  final targets = finder.hitTestable();
  await waitFor(tester, targets);
  await tester.tap(targets.first);
  await tester.pumpAndSettle();
}

Future<void> openTab(WidgetTester tester, String label) => tap(
  tester,
  find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
);

Future<void> searchSettings(
  WidgetTester tester,
  String query,
  String result,
) async {
  final search = find.widgetWithText(OutlinedButton, 'Search Settings');
  await tester.ensureVisible(search);
  await tester.pumpAndSettle();
  await tap(tester, search);
  await tester.enterText(find.byType(TextField), query);
  await tap(
    tester,
    find.descendant(
      of: find.byType(SettingsSearchScreen),
      matching: find.text(result),
    ),
  );
}

Future<void> reveal(WidgetTester tester, Finder target, Type screen) async {
  await tester.scrollUntilVisible(
    target,
    240,
    scrollable: find
        .descendant(of: find.byType(screen), matching: find.byType(Scrollable))
        .first,
  );
  await tester.pumpAndSettle();
}

Finder textFieldWithHint(String hint) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.hintText == hint,
  description: 'the text field with hint "$hint"',
);

double contrast(Color foreground, Color background) {
  final text = Color.alphaBlend(foreground, background).computeLuminance();
  final surface = background.computeLuminance();
  return text > surface
      ? (text + 0.05) / (surface + 0.05)
      : (surface + 0.05) / (text + 0.05);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Android startup, settings, vehicle, fuel, recording, and folder restore',
    (tester) async {
      expect(Platform.isAndroid, isTrue, reason: 'Run this suite on Android.');
      // Exercise the native channels first. Replay deterministic location fixes
      // for the recording so the test can run on a stationary device.
      await Geolocator.isLocationServiceEnabled();
      await Geolocator.checkPermission();
      final platform = GeolocatorPlatform.instance;
      final gps = FakeGeolocator();
      GeolocatorPlatform.instance = gps;

      final previousPath = await getDatabasesPath();
      final sandbox = await (await getTemporaryDirectory()).createTemp(
        'arclo-android-',
      );
      await databaseFactory.setDatabasesPath(sandbox.path);
      Directory? exportedFolder;
      addTearDown(() async {
        if (TripService.instance.isRecording) {
          await TripService.instance.discardCurrentTrip();
        }
        GeolocatorPlatform.instance = platform;
        await gps.close();
        await DatabaseHelper.instance.close();
        await databaseFactory.setDatabasesPath(previousPath);
        await sandbox.delete(recursive: true);
        await exportedFolder?.delete(recursive: true);
      });

      await MapSettingsService.instance.markProviderIntroSeen();
      // The app and emulator renderer are real. Keep this test off public
      // tile servers so connectivity cannot make the test fail.
      await MapSettingsService.instance.setSourceMode(MapSourceMode.offline);
      app.main();
      await waitFor(tester, find.byType(HomeMap));
      expect(
        Theme.of(tester.element(find.byType(HomeMap))).platform,
        TargetPlatform.android,
      );
      expect(find.byType(LiquidGlassSurface), findsWidgets);
      expect(find.byType(NavigationBar), findsOneWidget);

      await openTab(tester, 'Compass');
      expect(find.byType(CompassScreen), findsOneWidget);
      await openTab(tester, 'Settings');
      expect(find.byType(SettingsScreen), findsOneWidget);

      await searchSettings(tester, 'change walking mode', 'Tracking Preset');
      await tap(tester, find.text('Walk'));
      final movement = find.byKey(TrackingSection.minMovementSliderKey);
      await reveal(tester, movement, SettingsScreen);
      expect(tester.widget<ValueWheel>(movement).value, 3);
      await tester.drag(movement, const Offset(-120, 0));
      await tester.pumpAndSettle();
      expect(
        TrackingSettingsService.instance.cachedPreset,
        TrackingPreset.custom,
      );
      expect(
        TrackingSettingsService.instance.cachedTuning(
          TrackingParameter.minMovement,
        ),
        greaterThan(3),
      );

      await searchSettings(
        tester,
        'minimun heading speed',
        'Minimum Heading Speed',
      );
      expect(find.byType(TrackingTuningScreen), findsOneWidget);
      final headingWheel = find.text('Minimum Heading Speed');
      expect(headingWheel.hitTestable(), findsOneWidget);
      expect(
        find.byKey(ValueKey(TrackingParameter.courseSpeed.key)).hitTestable(),
        findsOneWidget,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();

      await searchSettings(tester, 'car arrow', 'Vehicle Marker Color');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Hex color'),
        'F08030',
      );
      await tap(tester, find.text('Save'));
      expect(
        MapSettingsService.instance.vehicleMarkerColor,
        const Color(0xFFF08030),
      );

      await searchSettings(tester, 'disk space', 'App Storage');
      expect(find.byType(AppStorageScreen), findsOneWidget);
      await waitFor(tester, find.text('Storage breakdown'));
      expect(find.text('Trip Database'), findsOneWidget);
      expect(find.text('Exports'), findsOneWidget);
      expect(find.text('Map Tile Cache'), findsOneWidget);
      await tap(tester, find.text('Offline Maps'));
      expect(find.byType(OfflineMapsScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await waitFor(tester, find.text('Storage breakdown'));
      await tap(tester, find.byTooltip('Refresh storage'));
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();

      final darkTheme = find.text('Dark');
      await reveal(tester, darkTheme, SettingsScreen);
      await tap(tester, darkTheme);
      final settingsContext = tester.element(find.byType(SettingsScreen));
      expect(Theme.of(settingsContext).brightness, Brightness.dark);
      expect(
        Theme.of(settingsContext).scaffoldBackgroundColor,
        AppColors.dark.background,
      );

      const vehicleName = 'Android test car';
      final addVehicle = find.text('Add Vehicle');
      await reveal(tester, addVehicle, SettingsScreen);
      await tap(tester, addVehicle);
      await tester.enterText(textFieldWithHint('Required'), vehicleName);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final saveVehicle = find.text('Save Vehicle');
      await reveal(tester, saveVehicle, VehicleEditorScreen);
      await tap(tester, saveVehicle);
      final vehicle = (await VehicleService.instance.getVehicles()).single;
      expect(vehicle.name, vehicleName);
      await tap(tester, find.text(vehicleName));
      final addFuel = find.text('Add Fuel');
      await reveal(tester, addFuel, VehicleDetailsScreen);
      await tap(tester, addFuel);
      await tester.enterText(textFieldWithHint('43102'), '1000');
      await tester.enterText(textFieldWithHint('42.3'), '40');
      await tester.enterText(textFieldWithHint('3.05'), '2.5');
      FocusManager.instance.primaryFocus?.unfocus();
      await tap(tester, find.text('Save'));
      final fill = (await FuelService.instance.getFuelEntries(
        vehicle.id!,
      )).single;
      expect(fill.effectiveTotalCost, 100);
      expect(fill.odometer, 1000);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await openTab(tester, 'Home');
      await tap(tester, find.text('Start Drive'));
      await tap(tester, find.text('Start'));
      await waitFor(tester, find.text('Stop & Save'));
      expect(gps.isStreaming, isTrue);
      final activeTrip = TripService.instance.currentTripId;
      gps.emitError(const LocationServiceDisabledException());
      await waitFor(tester, find.text('GPS connection lost'));
      await tap(tester, find.text('Reconnect GPS'));
      expect(TripService.instance.currentTripId, activeTrip);
      expect(gps.activeListeners, 1);
      final now = DateTime.now();
      for (var index = 0; index < 4; index++) {
        gps.emit(
          fix(
            latitude: 12.9 + index * 0.0001,
            speed: 1.4,
            heading: 0,
            at: now.add(Duration(seconds: index * 6)),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      final marker = find.descendant(
        of: find.byType(HomeMap),
        matching: find.byIcon(Icons.navigation_rounded),
      );
      await waitFor(tester, marker);
      expect(tester.widget<Icon>(marker).color, const Color(0xFFF08030));
      expect(find.text('Recording'), findsOneWidget);

      gps.failNextStream = true;
      await tap(tester, find.text('Pause'));
      expect(find.text('Paused'), findsOneWidget);
      await tap(tester, find.text('Resume'));
      await tap(tester, find.text('Stop & Save'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Trip name (optional)'),
        'Android walk',
      );
      gps.failNextStream = true;
      await tap(tester, find.text('Save'));
      await waitFor(tester, find.text('Start Drive'));
      final recorded = (await TripService.instance.getTrips()).single;
      expect(recorded.name, 'Android walk');
      expect(recorded.savedRoute, RouteView.both);
      expect(recorded.pointCount, greaterThanOrEqualTo(2));

      await openTab(tester, 'Trips');
      expect(find.byType(TripHistoryScreen), findsOneWidget);
      await tap(tester, find.text('Android walk'));
      expect(find.byType(TripDetailsScreen), findsOneWidget);
      await tap(tester, find.byTooltip('Add to Favorites'));
      expect(find.byTooltip('Remove from Favorites'), findsOneWidget);
      final fullScreen = find.byTooltip('Open full-screen map');
      await reveal(tester, fullScreen, TripDetailsScreen);
      await tap(tester, fullScreen);
      expect(find.byType(TripMapScreen), findsOneWidget);
      final routeSelector = find.descendant(
        of: find.byType(TripMapScreen),
        matching: find.byType(RouteViewSelector),
      );
      for (final view in RouteView.values) {
        await tap(
          tester,
          find.descendant(of: routeSelector, matching: find.text(view.label)),
        );
        expect(tester.widget<RouteViewSelector>(routeSelector).view, view);
      }
      await tap(tester, find.byTooltip('Exit full screen'));
      expect(find.byType(TripDetailsScreen), findsOneWidget);

      // Round-trip an actual export using the Android filesystem and SQLite.
      exportedFolder = Directory(await TripService.instance.exportAllTrips());
      final result = await TripImportService.instance.importExportFolder(
        exportedFolder,
      );
      expect(result.failures, isEmpty);
      expect(result.duplicates, 1);
      await TripService.instance.clearAllTrips();
      final restored = await TripImportService.instance.importExportFolder(
        exportedFolder,
      );
      expect(restored.failures, isEmpty);
      expect(restored.imported, 1);
      final restoredTrip = (await TripService.instance.getTrips()).single;
      expect(restoredTrip.isFavorite, isTrue);
      expect(restoredTrip.savedRoute, RouteView.both);
      expect(restoredTrip.pointCount, recorded.pointCount);
      expect(restoredTrip.vehicleId, vehicle.id);
      expect(await VehicleService.instance.getVehicles(), hasLength(1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets('Android ${brightness.name} colors and Liquid Glass pixels', (
      tester,
    ) async {
      expect(Platform.isAndroid, isTrue);
      final boundary = GlobalKey();
      const glass = ValueKey('glass');
      var taps = 0;
      final theme = brightness == Brightness.dark
          ? AppTheme.dark()
          : AppTheme.light();

      Future<void> mount({required bool highContrast}) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                highContrast: highContrast,
                disableAnimations: true,
                textScaler: const TextScaler.linear(2),
              ),
              child: GlassAccessibility(child: child!),
            ),
            home: Scaffold(
              body: Center(
                child: RepaintBoundary(
                  key: boundary,
                  child: SizedBox(
                    width: 180,
                    height: 120,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        const Positioned.fill(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: ColoredBox(color: Colors.black)),
                              Expanded(child: ColoredBox(color: Colors.white)),
                            ],
                          ),
                        ),
                        LiquidGlassSurface(
                          key: glass,
                          weight: GlassWeight.navigation,
                          borderRadius: BorderRadius.circular(20),
                          showShadow: false,
                          child: InkWell(
                            onTap: () => taps++,
                            child: const SizedBox(
                              width: 140,
                              height: 90,
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: Text(
                                  'Map',
                                  style: TextStyle(fontSize: 14),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<List<int>> pixels() async {
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await render.toImage();
        try {
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          int red(int x, int y) => data.getUint8((y * image.width + x) * 4);
          return [
            red(88, 60),
            red(92, 60),
            red(52, 60),
            red(128, 60),
            red(88, 5),
            red(92, 5),
          ];
        } finally {
          image.dispose();
        }
      }

      await mount(highContrast: false);
      final context = tester.element(find.byKey(glass));
      final colors = AppColors.of(context);
      expect(Theme.of(context).platform, TargetPlatform.android);
      expect(Theme.of(context).colorScheme.primary, colors.brand);
      expect(tester.getSize(find.text('Map')).height, greaterThanOrEqualTo(28));
      expect(
        contrast(colors.textPrimary, colors.background),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(colors.textSecondary, colors.surfaceBase),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(colors.textOnBrand, colors.brand),
        greaterThanOrEqualTo(4.5),
      );
      expect(find.byType(BackdropFilter), findsOneWidget);
      final translucent = await pixels();
      final backdropRange = translucent[3] - translucent[2];
      expect(
        translucent[5] - translucent[4],
        255,
        reason: 'The backdrop outside the rim stays crisp.',
      );
      expect(
        backdropRange,
        greaterThan(18),
        reason: 'The backdrop shows through the material.',
      );
      expect(
        (translucent[1] - translucent[0]).abs(),
        lessThan(backdropRange / 2),
        reason: 'The renderer softens the edge behind glass.',
      );

      await mount(highContrast: true);
      expect(find.byType(BackdropFilter), findsNothing);
      final opaque = await pixels();
      expect(opaque.take(4).toSet(), hasLength(1));
      await tap(tester, find.byKey(glass));
      expect(taps, 1);
      expect(tester.takeException(), isNull);
    });
  }
}
