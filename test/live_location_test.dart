import 'dart:io';

import 'package:car_tracker/core/location/accuracy_mode.dart';
import 'package:car_tracker/core/location/recording_timestamp.dart';
import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/database/database_helper.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/screens/home/home_screen.dart';
import 'package:car_tracker/screens/home/widgets/home_bottom_card.dart';
import 'package:car_tracker/screens/home/widgets/home_map.dart';
import 'package:car_tracker/services/location_service.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

import 'support/fake_platform_location.dart';
import 'support/stub_tile_cache.dart';
import 'support/test_database.dart';

Future<void> settle(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Lets real database work finish between pumped frames.
///
/// A widget test's clock is fake and sqflite's is not, so anything the screen
/// awaits has to be given real time in a gap where nothing is being pumped.
Future<void> breathe(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 200)),
  );
  await settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeGeolocator geolocator;

  setUpAll(() async {
    await useIsolatedDatabase('live_location');
    stubCompassChannel();
    stubTileCache('live_location');

    await MapSettingsService.instance.load();
    await TrackingSettingsService.instance.loadStopThreshold();
    await TrackingSettingsService.instance.loadAccuracyMode();
  });

  setUp(() {
    geolocator = FakeGeolocator();
    GeolocatorPlatform.instance = geolocator;
  });

  tearDown(() async {
    await geolocator.close();
    if (TripService.instance.isRecording) {
      await TripService.instance.discardCurrentTrip();
    }
  });

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 3, 900 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: HomeScreen())),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await settle(tester);
  }

  LocationPoint? markerPointOf(WidgetTester tester) =>
      tester.widget<HomeMap>(find.byType(HomeMap)).currentPoint;

  testWidgets(
    'Home ignores future fixes and distinguishes failed saves and GPS silence',
    (tester) async {
      await tester.runAsync(
        () => VehicleService.instance.createVehicle(
          const Vehicle(name: 'Test car', isDefault: true),
        ),
      );
      await pumpHome(tester);
      await tester.runAsync(() async {
        await tester.tap(find.text('Start Drive'));
        await Future<void>.delayed(const Duration(milliseconds: 250));
      });
      await breathe(tester);
      await tester.runAsync(() async {
        await tester.tap(find.text('Start'));
        await Future<void>.delayed(const Duration(milliseconds: 250));
      });
      await breathe(tester);
      final recorder = TripService.instance;
      final tripId = recorder.currentTripId!;
      expect(find.text('Waiting for GPS'), findsOneWidget);

      final db = await tester.runAsync(() => DatabaseHelper.instance.database);
      const table = DatabaseConstants.locationPointsTable;
      const filterColumn = DatabaseConstants.pointIsFiltered;
      await tester.runAsync(
        () => db!.execute('''
        CREATE TRIGGER reject_filtered_point BEFORE INSERT ON $table
        WHEN NEW.$filterColumn = 1
        BEGIN SELECT RAISE(ABORT, 'test write failure'); END
      '''),
      );
      try {
        geolocator.emit(
          fix(
            speed: 0,
            latitude: 40,
            at: DateTime.now().add(const Duration(hours: 1)),
          ),
        );
        await breathe(tester);
        expect(find.text('Waiting for GPS'), findsOneWidget);

        geolocator.emit(fix(speed: 0));
        await breathe(tester);
        expect(find.text('Recording'), findsOneWidget);
        geolocator.emit(fix(speed: 0));
        await breathe(tester);
        expect(find.text('Recording'), findsOneWidget);
        expect(recorder.routeSaveHealth.value.lastSavedAt, isNull);

        await tester.runAsync(() async {
          await expectLater(recorder.flushForTesting(), throwsException);
          // The accepted point preceded the failed insert in the same batch.
          expect(await recorder.getRoute(tripId), isEmpty);
        });
        await tester.pump();
        expect(find.text('Save failed'), findsOneWidget);
        expect(recorder.routeSaveHealth.value.lastSavedAt, isNull);
        final card = tester.widget<HomeBottomCard>(find.byType(HomeBottomCard));
        expect(card.recordingDetails?.lastFixAt, isNotNull);
        expect(card.recordingDetails?.lastSavedAt, isNull);

        geolocator.emit(fix(speed: 0));
        await breathe(tester);
        expect(find.text('Save failed'), findsOneWidget);
      } finally {
        await tester.runAsync(
          () => db!.execute('DROP TRIGGER reject_filtered_point'),
        );
      }
      await tester.runAsync(() async {
        await recorder.flushForTesting();
        final route = await recorder.getRoute(tripId);
        expect(route, hasLength(3));
        expect(route.map((point) => point.latitude), everyElement(12.9));
        expect(route.where((point) => point.isOnRoute), hasLength(1));
        expect(route.map((point) => point.timestamp).toSet(), hasLength(3));
      });
      await tester.pump();
      expect(find.text('Save failed'), findsNothing);
      expect(find.text('Recording'), findsOneWidget);
      final firstRouteSave = recorder.routeSaveHealth.value.lastSavedAt;
      expect(firstRouteSave, isNotNull);
      final card = tester.widget<HomeBottomCard>(find.byType(HomeBottomCard));
      expect(card.recordingDetails?.lastSavedAt, firstRouteSave);
      geolocator.emit(fix(speed: 0));
      await breathe(tester);
      await tester.runAsync(recorder.flushForTesting);
      expect(recorder.routeSaveHealth.value.lastSavedAt, firstRouteSave);
      expect(geolocator.activeListeners, 1);
      final lastFix = tester
          .widget<HomeBottomCard>(find.byType(HomeBottomCard))
          .recordingDetails
          ?.lastFixAt;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 3)),
      );
      geolocator.emit(fix(at: DateTime.now().add(const Duration(hours: 1))));
      await breathe(tester);
      expect(
        tester
            .widget<HomeBottomCard>(find.byType(HomeBottomCard))
            .recordingDetails
            ?.lastFixAt,
        lastFix,
      );
      // Let the last valid fix expire while a deadline incorrectly reset by
      // the rejected sample would still be running.
      final remaining =
          const Duration(seconds: 31) - DateTime.now().difference(lastFix!);
      await tester.runAsync(() => Future<void>.delayed(remaining));
      await tester.pump();
      expect(find.text('No recent GPS fix'), findsOneWidget);
      expect(find.text('Reconnect GPS'), findsOneWidget);
      expect(TripService.instance.currentTripId, tripId);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'slow walking stays Recording until the stop detector confirms a break',
    (tester) async {
      final now = DateTime.now();
      geolocator.currentPosition = fix(
        at: now.subtract(const Duration(minutes: 2)),
      );
      await pumpHome(tester);

      await tester.tap(find.text('Car · Change mode'));
      await settle(tester);
      await tester.tap(find.text('Walk'));
      await settle(tester);
      await tester.runAsync(() async {
        await tester.tap(find.text('Start Walk'));
        await Future<void>.delayed(const Duration(milliseconds: 250));
      });
      await breathe(tester);

      // The beginning of this slow walk and break predates the GPS freshness
      // window. A recent sample still completes the detector's one-minute wait.
      geolocator.emit(
        fix(
          speed: 0.4,
          accuracy: 12,
          at: now.subtract(const Duration(seconds: 75)),
        ),
      );
      geolocator.emit(
        fix(
          speed: 0.4,
          accuracy: 12,
          latitude: 12.90003,
          at: now.subtract(const Duration(seconds: 70)),
        ),
      );
      geolocator.emit(
        fix(speed: 0, at: now.subtract(const Duration(seconds: 65))),
      );
      geolocator.emit(
        fix(speed: 0, at: now.subtract(const Duration(seconds: 10))),
      );
      await breathe(tester);
      expect(find.text('Recording'), findsOneWidget);
      expect(find.text('Stationary'), findsNothing);

      final db = await tester.runAsync(() => DatabaseHelper.instance.database);
      const stops = DatabaseConstants.stopsTable;
      await tester.runAsync(
        () => db!.execute("""
        CREATE TRIGGER reject_home_stop BEFORE INSERT ON $stops
        BEGIN SELECT RAISE(ABORT, 'stop insert failed'); END
      """),
      );
      try {
        geolocator.emit(fix(speed: 0));
        await breathe(tester);
        expect(find.text('Stop save failed'), findsOneWidget);
        final card = tester.widget<HomeBottomCard>(find.byType(HomeBottomCard));
        expect(card.recordingDetails?.gpsStatus, 'Stationary');
      } finally {
        await tester.runAsync(
          () => db!.execute('DROP TRIGGER reject_home_stop'),
        );
      }
      await tester.runAsync(TripService.instance.flushStopsForTesting);
      await tester.pump();
      expect(find.text('Stationary'), findsOneWidget);

      geolocator.emit(fix(speed: 1.2, latitude: 12.90005));
      await breathe(tester);
      expect(find.text('Recording'), findsOneWidget);
      expect(find.text('Stationary'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test('time skew tolerance clamps its boundary and rejects the next tick', () {
    final now = DateTime.now();
    final boundary = now.add(RecordingTimestamp.futureTolerance);
    LocationPoint point(DateTime at) => LocationPoint(
      latitude: 12.9,
      longitude: 77.5,
      altitude: 0,
      speed: 1,
      bearing: 0,
      accuracy: 5,
      timestamp: at,
    );
    expect(RecordingTimestamp.normalize(point(boundary), now)?.timestamp, now);
    expect(
      RecordingTimestamp.normalize(
        point(boundary.add(const Duration(microseconds: 1))),
        now,
      ),
      isNull,
    );
    final following = now.add(const Duration(milliseconds: 20));
    expect(
      RecordingTimestamp.normalize(point(following), following)?.timestamp,
      following,
    );
  });

  // -------------------------------------------------- the map without a trip

  group('the marker keeps up with the user when nothing is recording', () {
    testWidgets('a stream is open from the moment Home appears', (
      tester,
    ) async {
      await pumpHome(tester);

      // The screen used to show wherever the user happened to be when it was
      // built and stay there until they pressed record, so the one question
      // the map answers was wrong for as long as they stood still.
      expect(geolocator.isStreaming, isTrue);
      expect(TripService.instance.isRecording, isFalse);
    });

    testWidgets('exactly one, not one per interested party', (tester) async {
      await pumpHome(tester);

      // Two platform subscriptions would mean two sets of fixes for the same
      // journey, twice the drain, and two slightly different answers about
      // where the vehicle is.
      expect(geolocator.streamRequests, 1);
      expect(geolocator.activeListeners, 1);
    });

    testWidgets('a fix moves the marker', (tester) async {
      await pumpHome(tester);

      geolocator.emit(fix(latitude: 12.95, longitude: 77.55));
      await breathe(tester);

      final point = markerPointOf(tester);
      expect(point, isNotNull);
      expect(point!.latitude, closeTo(12.95, 1e-9));
      expect(point.longitude, closeTo(77.55, 1e-9));
    });

    testWidgets('and moves again, rather than sticking to the first', (
      tester,
    ) async {
      await pumpHome(tester);

      geolocator.emit(fix(latitude: 12.95));
      await breathe(tester);
      geolocator.emit(fix(latitude: 13.05));
      await breathe(tester);

      expect(markerPointOf(tester)!.latitude, closeTo(13.05, 1e-9));
    });

    testWidgets('without recording any of it', (tester) async {
      await pumpHome(tester);

      geolocator.emit(fix(latitude: 12.95));
      geolocator.emit(fix(latitude: 13.05));
      await breathe(tester);

      // The decisive one. Watching where you are is not the same as keeping a
      // record of where you have been, and only one of those the user asked
      // for.
      expect(TripService.instance.isRecording, isFalse);
      expect(TripService.instance.currentTripId, isNull);

      // Nor is anything drawn as a route: the red raw-trace polyline used to
      // be appended to on every fix, whether or not a trip was open.
      final map = tester.widget<HomeMap>(find.byType(HomeMap));
      expect(map.rawSegments.expand((s) => s), isEmpty);
      expect(map.filteredSegments.expand((s) => s), isEmpty);
    });
  });

  // ------------------------------------------------------- what it costs

  group('the idle stream is cheaper than a recording one', () {
    test('it asks for less, and lets the platform rest', () {
      final live = LocationAccuracyMode.liveSettings();
      final recording = LocationAccuracyMode.navigation.platformSettings();

      // A parked phone does not need navigation-grade fixes several times a
      // second, and asking for them is how a tracker becomes the app that
      // flattens your battery while you are not using it.
      expect(live.accuracy, isNot(recording.accuracy));
      expect(live.distanceFilter, greaterThan(0));
      expect(recording.distanceFilter, 0);
    });

    test('the service reports which configuration is open', () {
      final service = LocationService();
      expect(service.purpose, isNull);
      addTearDown(service.dispose);
    });
  });

  // -------------------------------------- following a mid-journey mode change

  /// Only one part of a travel profile lives on the platform: Core Location's
  /// activity hint. Everything else — the route filter, the stop detector, the
  /// map's bearing gate — is applied in-process, so a mid-journey mode change
  /// touches the sensor exactly once and only for the hint.
  ///
  /// Tested here rather than through Home: driving a live recording in a
  /// widget test means a real FlutterMap, which never reaches quiescence
  /// because it keeps requesting tiles.
  ///
  /// What these cannot show is the hint itself.
  /// `LocationAccuracyMode.platformSettings` branches on `Platform.isIOS` /
  /// `Platform.isAndroid` and returns a plain `LocationSettings` on the test
  /// host, so there is no `AppleSettings.activityType` to read. That each mode
  /// maps to a distinct activity type is covered in `travel_mode_test.dart`;
  /// that the hint reaches Core Location is device-only.
  group('the marker never claims a direction it does not have', () {
    LocationPoint here() => LocationPoint(
      latitude: 12.9,
      longitude: 77.5,
      altitude: 0,
      speed: 0,
      bearing: 0,
      accuracy: 5,
      timestamp: DateTime.now(),
    );

    Future<void> pumpMarker(WidgetTester tester, double? bearing) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeMap(
              mapController: MapController(),
              rawSegments: const [],
              filteredSegments: const [],
              currentPoint: here(),
              // Without this the camera opens over Dubai and the marker is
              // never built, which would make every absence here vacuous.
              initialLocation: here(),
              markerBearing: bearing,
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('the marker is on screen either way', (tester) async {
      // Guards the two assertions below from passing because nothing was
      // drawn at all.
      await pumpMarker(tester, null);
      expect(find.byType(MarkerLayer), findsOneWidget);
    });

    testWidgets('no course means no arrow', (tester) async {
      await pumpMarker(tester, null);

      // A null bearing used to be coerced to zero, which drew a confident
      // arrow pointing north — at a standstill, at the start of every trip,
      // and for the whole of a resumed one whose travel mode had been lost.
      // North is a direction, not a way of saying "unknown".
      expect(find.byIcon(Icons.navigation_rounded), findsNothing);
    });

    testWidgets('a course brings the arrow back', (tester) async {
      await pumpMarker(tester, 137);
      expect(find.byIcon(Icons.navigation_rounded), findsOneWidget);
    });

    testWidgets('and a non-finite one is treated as no course', (tester) async {
      await pumpMarker(tester, double.nan);
      expect(find.byIcon(Icons.navigation_rounded), findsNothing);
    });
  });

  // ------------------------------------------- the recorder and the map agree

  group('coming back to a recording', () {
    test('the orientation controller is part of what has to agree', () {
      // `_reconcileWithRecorder` corrected the screen's flags against
      // TripService and left the orientation controller behind, so the map
      // could be reading the phone's compass into a live drive.
      final source = File(
        'lib/screens/home/home_screen.dart',
      ).readAsStringSync();

      final reconcile = source.substring(
        source.indexOf('void _reconcileWithRecorder'),
        source.indexOf('void dispose'),
      );
      expect(reconcile, contains('_orientation.setTracking(recording)'));
    });
  });
}
