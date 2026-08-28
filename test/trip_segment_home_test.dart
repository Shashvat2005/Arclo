import 'package:car_tracker/core/travel/travel_mode.dart';
import 'dart:io';

import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/screens/home/home_screen.dart';
import 'package:car_tracker/screens/home/widgets/travel_mode_selector.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:car_tracker/services/travel_mode_service.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter/material.dart';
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

Future<void> breathe(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 250)),
  );
  await settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeGeolocator geolocator;

  setUpAll(() async {
    await useIsolatedDatabase('trip_segment_home');
    stubCompassChannel();
    stubTileCache('trip_segment_home');

    await MapSettingsService.instance.load();
    await TrackingSettingsService.instance.loadStopThreshold();
    await TrackingSettingsService.instance.loadAccuracyMode();
    await VehicleService.instance.createVehicle(const Vehicle(name: 'Camry'));
  });

  setUp(() {
    geolocator = FakeGeolocator();
    GeolocatorPlatform.instance = geolocator;
    TravelModeService.instance.clearCurrent();
  });

  tearDown(() async {
    await geolocator.close();
    if (TripService.instance.isRecording) {
      await TripService.instance.discardCurrentTrip();
    }
  });

  Future<void> pumpHome(WidgetTester tester, {double width = 390}) async {
    tester.view.physicalSize = Size(width * 3, 900 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: HomeScreen())),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await settle(tester);

    // Home reads tracking settings, checks for interrupted trips and asks for
    // a fix on the way up, all against real SQLite and real time. A fixed
    // delay is enough on an idle machine and is not enough when the rest of
    // the suite is running beside it, so this waits for the control to exist
    // rather than assuming it does by now.
    for (var i = 0; i < 20; i++) {
      if (find.byType(TravelModeSelector).evaluate().isNotEmpty) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await settle(tester, frames: 4);
    }
  }

  group('before recording', () {
    testWidgets('the four modes are offered as a segmented control', (
      tester,
    ) async {
      await pumpHome(tester);

      expect(find.byType(TravelModeSelector), findsOneWidget);
      expect(find.byType(ActiveTravelModeChip), findsNothing);
      for (final mode in TravelMode.values) {
        expect(find.text(mode.shortLabel), findsOneWidget);
      }
    });

    testWidgets('choosing one opens no stream and starts no trip', (
      tester,
    ) async {
      await pumpHome(tester);
      final before = geolocator.streamRequests;

      await tester.tap(find.text(TravelMode.train.shortLabel));
      await settle(tester);

      expect(TravelModeService.instance.current, TravelMode.train);
      expect(geolocator.streamRequests, before);
      expect(TripService.instance.isRecording, isFalse);
    });

    testWidgets('the selector is live, not locked', (tester) async {
      await pumpHome(tester);

      // It used to be disabled for the whole of a recording. Now it is only
      // unavailable while a trip is mid-start or mid-save, and Home swaps it
      // for the chip once recording is under way.
      final selector = tester.widget<TravelModeSelector>(
        find.byType(TravelModeSelector),
      );
      expect(selector.enabled, isTrue);
    });
  });

  /// Which control Home shows, asserted from the source.
  ///
  /// A widget test would have to drive a real recording behind a live
  /// FlutterMap, which never reaches quiescence — the map keeps requesting
  /// tiles — so the test would be of the harness rather than of the swap. The
  /// chip's own behaviour is covered in `trip_segment_ui_test.dart`.
  test('recording swaps the segmented control for the chip', () {
    final source = File(
      'lib/screens/home/home_screen.dart',
    ).readAsStringSync();

    final build = source.substring(source.indexOf('if (_mode == HomeMode.navigation)'));

    expect(build, contains('else if (_tracking)'));
    expect(
      build.indexOf('ActiveTravelModeChip'),
      lessThan(build.indexOf('TravelModeSelector(')),
      reason: 'the chip is the recording branch',
    );
  });

  /// The constraint stated three times in the brief, asserted where it can be
  /// asserted without a live map: changing travel mode must not touch the
  /// location stream.
  ///
  /// Two halves, because the guarantee has two halves. The recorder cannot
  /// restart GPS because it has no reference to the thing that owns it — that
  /// is structural, and the first test says so. Home has such a reference, and
  /// the second test says its mode-change path does not use it.
  group('a mode change cannot restart GPS', () {
    test('the recorder has no way to reach the location stream', () {
      final source = File(
        'lib/services/trip/trip_service.dart',
      ).readAsStringSync();

      // Code, not prose. The doc on `changeTravelMode` explains at length that
      // this service holds no reference to LocationService, which means the
      // words are in the file; what must not be there is a use of them.
      final code = source
          .split('\n')
          .where((line) {
            final trimmed = line.trimLeft();
            return !trimmed.startsWith('//') && !trimmed.startsWith('///');
          })
          .join('\n');

      expect(code, contains('changeTravelMode'));
      expect(code, isNot(contains('location_service.dart')));
      expect(code, isNot(contains('LocationService')));
      expect(code, isNot(contains('startTracking')));
      expect(code, isNot(contains('startLiveUpdates')));
    });

    test('Home re-points the sensor, and does nothing else', () {
      final source = File(
        'lib/screens/home/home_screen.dart',
      ).readAsStringSync();

      final body = source.substring(
        source.indexOf('Future<void> _setTravelMode('),
        source.indexOf('String get _recordingStatus'),
      );

      // Core Location's activity hint cannot be changed without reopening the
      // stream, so the screen reopens it — one call, and only after the
      // segment is committed. Everything else a travel profile decides is
      // applied in-process by the recorder.
      expect(body, contains('changeTravelMode'));
      expect(body, contains('startTracking'));
      expect(
        'startTracking('.allMatches(body).length,
        1,
        reason: 'one reconfiguration, not a loop of them',
      );
      expect(
        body.indexOf('changeTravelMode'),
        lessThan(body.indexOf('startTracking')),
        reason: 'the segment is committed before the sensor is touched, so a '
            'sensor failure cannot cost the record of the change',
      );

      // It is a reconfiguration, never a teardown, and never the idle stream.
      expect(body, isNot(contains('stopTracking')));
      expect(body, isNot(contains('startLiveUpdates')));

      // And it neither starts nor ends a trip.
      expect(body, isNot(contains('startTrip')));
      expect(body, isNot(contains('finishTrip')));
      expect(body, isNot(contains('discardCurrentTrip')));
    });

    test('and a recording with no sensor does not read as healthy', () {
      final source = File(
        'lib/screens/home/home_screen.dart',
      ).readAsStringSync();

      final body = source.substring(
        source.indexOf('String get _recordingStatus'),
        source.indexOf('void _announceMode('),
      );

      // The status field displaces `_statusMessage` during a recording, so
      // without this a journey whose stream failed to reopen would go on
      // showing its travel mode as though nothing were wrong.
      expect(body, contains('_locationService.purpose == null'));
      expect(body, contains('GPS unavailable'));
    });

    test('nor does it clear the route the screen is holding', () {
      final source = File(
        'lib/screens/home/home_screen.dart',
      ).readAsStringSync();

      final body = source.substring(
        source.indexOf('Future<void> _setTravelMode('),
        source.indexOf('void _announceMode('),
      );

      expect(body, isNot(contains('_rawPoints')));
      expect(body, isNot(contains('_filteredPoints')));
    });

    test('and it confirms without asking', () {
      final source = File(
        'lib/screens/home/home_screen.dart',
      ).readAsStringSync();

      final body = source.substring(
        source.indexOf('Future<void> _setTravelMode('),
        source.indexOf('Future<void> _pickTravelMode('),
      );

      // A SnackBar, not a dialog: the user picked a mode because they are
      // getting off a train.
      expect(body, contains('SnackBar'));
      expect(body, isNot(contains('showDialog')));
    });
  });
}
