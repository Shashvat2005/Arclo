import 'dart:ui' show SemanticsAction;

import 'package:car_tracker/design/widgets/value_wheel.dart';
import 'package:car_tracker/core/location/accuracy_mode.dart';
import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/core/location/route_view.dart';
import 'package:car_tracker/database/dao/location_point_dao.dart';
import 'package:car_tracker/database/dao/trip_dao.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/screens/home/widgets/route_view_selector.dart';
import 'package:car_tracker/screens/home/widgets/save_trip_dialog.dart';
import 'package:car_tracker/screens/settings/widgets/tracking_tuning_screen.dart';
import 'package:car_tracker/screens/settings/widgets/tracking_section.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' show ActivityType;

import 'support/test_database.dart';

final DateTime t0 = DateTime.utc(2026, 8, 17, 8, 0, 0);

LocationPoint fix({
  int second = 0,
  double north = 0,
  double speed = 12,
  double accuracy = 5,
}) {
  return LocationPoint(
    latitude: north / 111190.0,
    longitude: 0,
    altitude: 10,
    speed: speed,
    bearing: 0,
    accuracy: accuracy,
    timestamp: t0.add(Duration(seconds: second)),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final service = TripService.instance;
  late int vehicleId;

  setUpAll(() async {
    await useIsolatedDatabase('route_view');
    await TrackingSettingsService.instance.loadStopThreshold();
    await TrackingSettingsService.instance.loadAccuracyMode();
    await TrackingSettingsService.instance.loadFilterSettings();
    vehicleId = (await VehicleService.instance.createVehicle(
      const Vehicle(name: 'Camry'),
    ))!;
  });

  tearDown(() async {
    if (service.isRecording) {
      await service.finishTrip(endPoint: fix(second: 9999, north: 9999));
    }
  });

  Future<int> startTrip() async {
    await service.startTrip(
      name: 'Trip',
      startPoint: fix(),
      vehicleId: vehicleId,
    );
    return service.currentTripId!;
  }

  group('every usable fix is kept', () {
    test('a fix the filter rejects is still written, and marked', () async {
      final id = await startTrip();

      // The first fix the filter sees is always accepted — there is nothing
      // to compare it against — so the route needs a point before a rejection
      // is even possible.
      await service.recordPoint(fix(second: 2, north: 150));

      // Moves far too little to join the route: well inside both the movement
      // threshold and the fix's own uncertainty.
      final update = await service.recordPoint(
        fix(second: 4, north: 150.2, speed: 0),
      );
      await service.flushForTesting();

      expect(update.accepted, isFalse, reason: 'it did not join the route');

      final stored = await LocationPointDao().getByTripId(id);
      final rejected = stored.offRoute;

      // The point that mattered: it used to be dropped on the floor, and the
      // only copy of what the sensor reported went with it.
      expect(rejected, isNotEmpty);
      expect(rejected.single.isFiltered, 1);
    });

    test('an accepted fix is marked as being on the route', () async {
      final id = await startTrip();

      final update = await service.recordPoint(fix(second: 5, north: 120));
      await service.flushForTesting();

      expect(update.accepted, isTrue);

      final stored = await LocationPointDao().getByTripId(id);
      expect(stored.onRoute, isNotEmpty);
      expect(stored.onRoute.every((p) => p.isFiltered == 0), isTrue);
    });

    test('the two sets partition the stored points', () async {
      final id = await startTrip();

      for (var i = 1; i <= 8; i++) {
        // Alternating real movement and a fix that has barely moved.
        await service.recordPoint(
          i.isEven
              ? fix(second: i * 3, north: i * 120.0)
              : fix(second: i * 3, north: i * 120.0 - 119.8, speed: 0),
        );
      }
      await service.flushForTesting();

      final stored = await LocationPointDao().getByTripId(id);

      expect(stored.onRoute.length + stored.offRoute.length, stored.length);
      expect(stored.onRoute, isNotEmpty);
      expect(stored.offRoute, isNotEmpty);
    });
  });

  group('measurement still comes from the route alone', () {
    test('rejected fixes do not inflate the distance', () async {
      final id = await startTrip();

      // A straight run north, with a jittery near-duplicate beside every real
      // fix. Those are exactly the readings the filter exists to exclude, and
      // summing across them would add distance the vehicle never travelled.
      for (var i = 1; i <= 10; i++) {
        await service.recordPoint(fix(second: i * 4, north: i * 100.0));
        await service.recordPoint(
          fix(second: i * 4 + 1, north: i * 100.0 + 0.3, speed: 0),
        );
      }

      await service.finishTrip(endPoint: fix(second: 60, north: 1000));

      final trip = await TripDao().getById(id);
      final stored = await LocationPointDao().getByTripId(id);

      expect(stored.offRoute, isNotEmpty, reason: 'the noise was stored');

      // ~1000 m of real travel. Generous bounds — the point is that the
      // rejected fixes did not add a second copy of the journey.
      expect(trip!.totalDistance, greaterThan(800));
      expect(trip.totalDistance, lessThan(1300));
    });
  });

  for (final savedRoute in RouteView.values) {
    test('saving ${savedRoute.label} persists the choice and points', () async {
      final id = await startTrip();
      await service.savePoint(fix(second: 1));
      await service.savePoint(
        fix(second: 2, north: 100).copyWith(isFiltered: 1),
      );
      await service.savePoint(fix(second: 3, north: 25));

      await service.finishTrip(
        endPoint: fix(second: 3, north: 25),
        savedRoute: savedRoute,
      );

      final trip = (await TripDao().getById(id))!;
      final points = await LocationPointDao().getByTripId(id);
      expect(trip.savedRoute, savedRoute);
      expect(points.onRoute.length, 2);
      expect(points.offRoute.length, savedRoute.showsOriginal ? 1 : 0);
      expect(trip.totalDistance, closeTo(25, 1));
      expect(trip.copyWith(name: 'Renamed').savedRoute, savedRoute);
    });
  }

  testWidgets('save dialog returns the selected route and optional name', (
    tester,
  ) async {
    ({String name, RouteView route})? selection;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  selection = await showSaveTripDialog(context),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Filtered'), findsOneWidget);
    expect(find.text('Original'), findsOneWidget);
    expect(find.text('Both'), findsOneWidget);
    await tester.enterText(find.byType(TextField), ' Morning drive ');
    await tester.tap(find.text('Original'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(selection, (name: 'Morning drive', route: RouteView.original));
  });

  group('the route filter is a stated preference', () {
    tearDown(() => TrackingSettingsService.instance.resetFilterSettings());

    test('it round-trips through the database', () async {
      await TrackingSettingsService.instance.saveFilterSettings(
        maxAccuracy: 42,
        minMovementDistance: 9,
      );

      final reloaded = await TrackingSettingsService.instance
          .loadFilterSettings();

      expect(reloaded.maxAccuracy, 42);
      expect(reloaded.minMovementDistance, 9);
    });

    test('values outside the supported range are clamped', () async {
      await TrackingSettingsService.instance.saveFilterSettings(
        maxAccuracy: 5000,
        minMovementDistance: -20,
      );

      final reloaded = await TrackingSettingsService.instance
          .loadFilterSettings();

      expect(reloaded.maxAccuracy, TrackingParameter.maxAccuracy.maximum);
      expect(
        reloaded.minMovementDistance,
        TrackingParameter.minMovement.minimum,
      );
    });

    test('saved speed ceiling is used at the start of a trip', () async {
      final settings = TrackingSettingsService.instance;
      await settings.saveTuning(TrackingParameter.maxSpeed, 8);
      expect((await settings.loadFilterSettings()).maxSpeed, 8);

      await startTrip();
      await service.recordPoint(fix(second: 1, speed: 5));
      final fast = await service.recordPoint(
        fix(second: 8, north: 25, speed: 20),
      );
      expect(fast.result.accepted, isFalse);
      expect(fast.savedPoint, isNull);
    });

    test(
      'a stricter accuracy setting keeps more fixes off the route',
      () async {
        Future<int> routeLengthWith(double maxAccuracy) async {
          await TrackingSettingsService.instance.saveFilterSettings(
            maxAccuracy: maxAccuracy,
          );
          final id = await startTrip();

          for (var i = 1; i <= 6; i++) {
            // Real movement every time, but reported with 25 m of doubt.
            await service.recordPoint(
              fix(second: i * 5, north: i * 200.0, accuracy: 25),
            );
          }
          await service.flushForTesting();

          final stored = await LocationPointDao().getByTripId(id);
          await service.discardCurrentTrip();
          return stored.onRoute.length;
        }

        final lenient = await routeLengthWith(60);
        final strict = await routeLengthWith(10);

        // The setting reaches the pipeline: at 10 m a 25 m fix cannot join the
        // route, at 60 m it can.
        expect(lenient, greaterThan(strict));
      },
    );
  });

  test(
    'tracking presets persist GPS, stops, and advanced settings together',
    () async {
      final settings = TrackingSettingsService.instance;
      final originalAccuracy = settings.cachedAccuracyMode;
      final originalThreshold = settings.cachedStopThreshold;
      final originalMaxAccuracy = settings.cachedFilterSettings.maxAccuracy;
      addTearDown(() async {
        await settings.applyPreset(TrackingPreset.car);
        await settings.saveAccuracyMode(originalAccuracy);
        await settings.saveStopThreshold(originalThreshold);
        await settings.saveFilterSettings(maxAccuracy: originalMaxAccuracy);
      });

      const stopThreshold = Duration(minutes: 4);
      await settings.saveAccuracyMode(LocationAccuracyMode.maximum);
      await settings.saveStopThreshold(stopThreshold);
      await settings.saveFilterSettings(maxAccuracy: 42);
      final previousFilterRead = settings.loadFilterSettings();
      await settings.applyPreset(TrackingPreset.walk);
      expect((await previousFilterRead).minMovementDistance, 3);

      final walk = await settings.loadFilterSettings();
      expect(settings.cachedPreset, TrackingPreset.walk);
      expect(walk.minMovementDistance, 3);
      expect(walk.maxAccuracy, 15);
      expect(walk.maxSpeed, 8);
      expect(walk.impliedSpeedSlack, 1.5);
      expect(settings.cachedTuning(TrackingParameter.stationarySpeed), 0.3);
      expect(settings.cachedTuning(TrackingParameter.movingSpeed), 0.8);
      expect(settings.cachedTuning(TrackingParameter.stopDrift), 10);
      expect(settings.cachedTuning(TrackingParameter.courseSpeed), 0.7);
      expect(settings.cachedActivityType, ActivityType.fitness);
      expect(await settings.loadAccuracyMode(), LocationAccuracyMode.balanced);
      expect(await settings.loadStopThreshold(), const Duration(minutes: 1));

      await settings.saveTuning(TrackingParameter.courseSpeed, 1);
      expect(settings.cachedPreset, TrackingPreset.custom);

      await settings.applyPreset(TrackingPreset.car);
      final car = await settings.loadFilterSettings();
      expect(settings.cachedPreset, TrackingPreset.car);
      expect(car.minMovementDistance, 5);
      expect(car.maxSpeed, 70);
      expect(car.maxAccuracy, 20);
      expect(
        await settings.loadAccuracyMode(),
        LocationAccuracyMode.navigation,
      );
      expect(await settings.loadStopThreshold(), const Duration(minutes: 2));
    },
  );

  test('every tracking edit marks the preset Custom and persists it', () async {
    final settings = TrackingSettingsService.instance;
    final accuracy = settings.cachedAccuracyMode;
    final threshold = settings.cachedStopThreshold;
    final maxAccuracy = settings.cachedFilterSettings.maxAccuracy;
    addTearDown(() async {
      await settings.applyPreset(TrackingPreset.car);
      await settings.saveAccuracyMode(accuracy);
      await settings.saveStopThreshold(threshold);
      await settings.saveFilterSettings(maxAccuracy: maxAccuracy);
    });

    for (final edit in <Future<void> Function()>[
      () => settings.saveAccuracyMode(
        settings.cachedAccuracyMode == LocationAccuracyMode.balanced
            ? LocationAccuracyMode.defaultMode
            : LocationAccuracyMode.balanced,
      ),
      () => settings.saveStopThreshold(
        settings.cachedStopThreshold + const Duration(minutes: 1),
      ),
      () => settings.saveFilterSettings(
        maxAccuracy: settings.cachedFilterSettings.maxAccuracy + 1,
      ),
      () => settings.saveActivityType(ActivityType.fitness),
    ]) {
      await settings.applyPreset(TrackingPreset.car);
      await edit();
      expect(settings.cachedPreset, TrackingPreset.custom);
      await settings.loadFilterSettings();
      expect(settings.cachedPreset, TrackingPreset.custom);
    }

    await settings.applyPreset(TrackingPreset.walk);
    await settings.saveTuning(TrackingParameter.minMovement, 3);
    expect(settings.cachedPreset, TrackingPreset.walk);
    await settings.applyPreset(TrackingPreset.custom);
    final tuning = await settings.loadFilterSettings();
    expect(settings.cachedPreset, TrackingPreset.custom);
    expect(tuning.minMovementDistance, 3);
    expect(settings.cachedActivityType, ActivityType.fitness);
  });

  testWidgets('tracking preset offers Custom and updates after a filter edit', (
    tester,
  ) async {
    final settings = TrackingSettingsService.instance;
    await tester.runAsync(() => settings.applyPreset(TrackingPreset.walk));
    final originalAccuracy = settings.cachedFilterSettings.maxAccuracy;
    addTearDown(() => settings.applyPreset(TrackingPreset.car));

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: TrackingSection())),
      ),
    );
    expect(find.text('Walk'), findsOneWidget);
    final slider = tester.widget<ValueWheel>(
      find.byKey(TrackingSection.maxAccuracySliderKey),
    );
    await tester.runAsync(() async {
      slider.onChangeEnd!(originalAccuracy + 1);
      await settings.loadFilterSettings();
    });
    await tester.pump();
    expect(find.text('Custom'), findsOneWidget);

    await tester.tap(find.text('Tracking Preset'));
    await tester.pumpAndSettle();
    expect(find.text('Car'), findsOneWidget);
    expect(find.text('Walk'), findsOneWidget);
    final customOption = find.text('Keep your current tracking settings.');
    await tester.runAsync(() async {
      await tester.tap(customOption);
      await settings.loadFilterSettings();
    });
    await tester.pumpAndSettle();
    expect(find.text('Custom'), findsOneWidget);
    expect(settings.cachedFilterSettings.maxAccuracy, originalAccuracy + 1);
  });

  testWidgets('an open Advanced Tracking wheel follows a preset change', (
    tester,
  ) async {
    final settings = TrackingSettingsService.instance;
    await tester.runAsync(() => settings.applyPreset(TrackingPreset.car));
    addTearDown(() => settings.applyPreset(TrackingPreset.car));
    await tester.pumpWidget(const MaterialApp(home: TrackingTuningScreen()));

    final wheel = find.byKey(ValueKey(TrackingParameter.maxSpeed.key));
    Finder speedLabel(String value) =>
        find.descendant(of: wheel, matching: find.text(value));
    expect(speedLabel('252 km/h'), findsOneWidget);

    await tester.runAsync(() => settings.applyPreset(TrackingPreset.walk));
    await tester.pumpAndSettle();
    expect(speedLabel('29 km/h'), findsOneWidget);
    expect(
      tester.getCenter(speedLabel('29 km/h')).dx,
      closeTo(tester.getCenter(wheel).dx, 2),
    );
  });

  group('choosing which route to look at', () {
    test('each view draws what its name says', () {
      expect(RouteView.filtered.showsFiltered, isTrue);
      expect(RouteView.filtered.showsOriginal, isFalse);

      expect(RouteView.original.showsOriginal, isTrue);
      expect(RouteView.original.showsFiltered, isFalse);

      expect(RouteView.both.showsFiltered, isTrue);
      expect(RouteView.both.showsOriginal, isTrue);
    });

    testWidgets('the route choice can be activated through semantics', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        RouteView? selection;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RouteViewSelector(
                view: RouteView.filtered,
                onChanged: (view) => selection = view,
              ),
            ),
          ),
        );
        final option = tester.getSemantics(
          find.bySemanticsLabel('Original route'),
        );
        final data = option.getSemanticsData();
        expect(data.hasAction(SemanticsAction.tap), isTrue);
        option.owner!.performAction(option.id, SemanticsAction.tap);
        expect(selection, RouteView.original);
      } finally {
        handle.dispose();
      }
    });

    test('the default is the route the figures refer to', () {
      expect(RouteView.defaultView, RouteView.filtered);
    });

    test('an unknown stored name falls back rather than throwing', () {
      expect(RouteView.fromName('walking'), RouteView.defaultView);
      expect(RouteView.fromName(null), RouteView.defaultView);
      expect(RouteView.fromName('both'), RouteView.both);
    });
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('advanced tracking fits a small ${platform.name} display', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 667);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform, brightness: Brightness.dark),
          builder: (_, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: 2,
            maxScaleFactor: 2,
            child: child!,
          ),
          home: const TrackingTuningScreen(),
        ),
      );
      await tester.scrollUntilVisible(find.text('Minimum Heading Speed'), 250);
      expect(find.text('Minimum Heading Speed'), findsOneWidget);
      if (platform == TargetPlatform.iOS) {
        final activity = find.text('GPS Activity Hint');
        await tester.scrollUntilVisible(
          activity,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(activity);
        await tester.tap(activity);
        await tester.pumpAndSettle();
        final settings = TrackingSettingsService.instance;
        final previous = settings.cachedActivityType;
        addTearDown(() => settings.saveActivityType(previous));
        final airborne = find.text('Airborne');
        await tester.ensureVisible(airborne);
        expect(airborne.hitTestable(), findsOneWidget);
        await tester.runAsync(() async {
          await tester.tap(airborne);
          await settings.loadFilterSettings();
        });
        await tester.pumpAndSettle();
        expect(settings.cachedActivityType, ActivityType.airborne);
        expect(find.text('Airborne'), findsOneWidget);
      } else {
        expect(find.text('GPS Activity Hint'), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });
  }

  group('the shipped filter default', () {
    test('is what an unconfigured install records with', () {
      const defaults = FilterSettings();

      expect(defaults.maxAccuracy, 20.0);
      expect(defaults.minMovementDistance, 5.0);
    });
  });
}
