import 'dart:io';

import 'package:car_tracker/database/database_helper.dart';
import 'package:car_tracker/screens/landing/landing.dart';
import 'package:car_tracker/services/location_service.dart';
import 'package:car_tracker/services/permission_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

import 'support/fake_platform_location.dart';
import 'support/test_database.dart';

/// Regression tests for the Android launch hang.
///
/// Arclo sat forever on "Preparing location" on Android. The splash awaited
/// `LocationService.getCurrentLocation`, which called
/// `Geolocator.getCurrentPosition` with no `timeLimit` — and geolocator only
/// applies a timeout when it is given one. iOS hid the defect because Core
/// Location answers from its cache; Android's provider waits for a fresh fix
/// that indoors, or on an emulator, never comes.
///
/// Two things had to be true for that to be fixed, and both are asserted
/// here: the splash must not depend on location at all, and a one-shot fix
/// must be bounded wherever it is still used.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeGeolocator geolocator;

  setUpAll(() async {
    await useIsolatedDatabase('android_startup');
    // Production opens the database before mounting the splash.
    await DatabaseHelper.instance.database;
  });

  setUp(() {
    geolocator = FakeGeolocator();
    GeolocatorPlatform.instance = geolocator;
    PermissionService.resetForTesting();
  });

  tearDown(() async {
    await geolocator.close();
    PermissionService.resetForTesting();
  });

  /// Pumps the splash and plays the entrance out.
  ///
  /// `pumpAndSettle` is unusable here — the progress line repeats while the
  /// app is working, so the tree never goes quiescent. Returns whether the
  /// screen reached the point where it would hand off to the shell.
  Future<bool> runSplash(WidgetTester tester) async {
    var ready = false;

    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: SplashScreen(onReady: () => ready = true)),
    );

    for (var i = 0; i < 40 && !ready; i++) {
      await tester.pump(const Duration(milliseconds: 60));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }

    return ready;
  }

  group('the splash cannot be held open by location', () {
    testWidgets('it starts when the platform never produces a fix', (
      tester,
    ) async {
      // The exact Android condition: the provider accepts the request and
      // never answers it.
      geolocator.hangCurrentPosition = true;

      expect(await runSplash(tester), isTrue);
    });

    testWidgets('it starts when permission is denied', (tester) async {
      geolocator.permission = LocationPermission.denied;
      geolocator.hangCurrentPosition = true;

      expect(await runSplash(tester), isTrue);
    });

    testWidgets('it starts when permission is denied forever', (tester) async {
      geolocator.permission = LocationPermission.deniedForever;

      expect(await runSplash(tester), isTrue);
    });

    testWidgets('it starts when location services are switched off', (
      tester,
    ) async {
      geolocator.serviceEnabled = false;

      expect(await runSplash(tester), isTrue);
    });

    testWidgets('it asks the sensor for nothing whatsoever', (tester) async {
      geolocator.hangCurrentPosition = true;

      expect(await runSplash(tester), isTrue);

      // The strongest form of the fix: not "the wait is now bounded" but
      // "there is no wait". A launch screen that never touches the sensor
      // cannot be held open by it under any device condition.
      expect(geolocator.currentPositionRequests, 0);
      expect(geolocator.streamRequests, 0);
      expect(geolocator.permissionRequests, 0);
    });

    test('and it holds no reference to location at all', () {
      final source = File(
        'lib/screens/landing/landing.dart',
      ).readAsStringSync();

      final code = source
          .split('\n')
          .where((line) => !line.trimLeft().startsWith('//'))
          .join('\n');

      expect(code, isNot(contains('LocationService')));
      expect(code, isNot(contains('PermissionService')));
      expect(code, isNot(contains('getCurrentLocation')));
      expect(code, isNot(contains('Preparing location')));
    });
  });

  group('a one-shot fix is bounded', () {
    test('it asks the platform for a deadline', () async {
      await LocationService().getCurrentLocation();

      // Without this the platform future is unbounded by design, which is
      // the whole of the original bug.
      expect(geolocator.lastTimeLimit, isNotNull);
      expect(geolocator.lastTimeLimit!.inSeconds, greaterThan(0));
    });

    test('it returns rather than hanging when no fix ever arrives', () async {
      geolocator.hangCurrentPosition = true;

      final point = await LocationService()
          .getCurrentLocation(timeout: const Duration(milliseconds: 50))
          .timeout(
            const Duration(seconds: 5),
            onTimeout: () => fail('getCurrentLocation never completed'),
          );

      // Nothing fresh and nothing cached is a null answer, not a stuck one.
      expect(point, isNull);
    });

    test('it falls back to the last known position', () async {
      geolocator.hangCurrentPosition = true;
      geolocator.lastKnown = fix(latitude: 51.5, longitude: -0.12);

      final point = await LocationService().getCurrentLocation(
        timeout: const Duration(milliseconds: 50),
      );

      // A fix from a minute ago beats no fix for a map camera.
      expect(point, isNotNull);
      expect(point!.latitude, closeTo(51.5, 0.0001));
    });

    test('a refusal is answered without asking for a position', () async {
      geolocator.permission = LocationPermission.deniedForever;

      expect(await LocationService().getCurrentLocation(), isNull);
      expect(geolocator.currentPositionRequests, 0);
    });

    test('so is location being switched off', () async {
      geolocator.serviceEnabled = false;

      expect(await LocationService().getCurrentLocation(), isNull);
      expect(geolocator.currentPositionRequests, 0);
    });
  });

  group('permission is asked for once', () {
    test('concurrent callers share a single platform request', () async {
      geolocator.permission = LocationPermission.denied;

      // Home starts `_loadCurrentLocation` and `_startLiveLocation` in the
      // same frame and both ask. Android keeps one result callback per
      // request, so the second overwrites the first and the first future is
      // never completed — a hang on Home rather than on the splash.
      final answers = await Future.wait([
        PermissionService().prepareForTracking(),
        PermissionService().prepareForTracking(),
        PermissionService().prepareForTracking(),
      ]);

      expect(geolocator.permissionRequests, 1);
      expect(answers, everyElement(isFalse));
    });

    test('a later request is free to ask again', () async {
      geolocator.permission = LocationPermission.denied;

      await PermissionService().prepareForTracking();
      await PermissionService().prepareForTracking();

      // Single-flight, not once-ever: the user may have changed their mind in
      // Settings between the two.
      expect(geolocator.permissionRequests, 2);
    });

    test('an already-granted permission prompts for nothing', () async {
      geolocator.permission = LocationPermission.whileInUse;

      expect(await PermissionService().prepareForTracking(), isTrue);
      expect(geolocator.permissionRequests, 0);
    });

    test('a permanent refusal is not re-prompted', () async {
      geolocator.permission = LocationPermission.deniedForever;

      expect(await PermissionService().prepareForTracking(), isFalse);
      // Android returns deniedForever without showing anything, so asking
      // again is a silent no-op that only looks like a prompt.
      expect(geolocator.permissionRequests, 0);
    });
  });

  group('Android back does not damage work in progress', () {
    test('the import sheet refuses to pop while it is copying', () {
      final source = File(
        'lib/screens/settings/offline/import_map_sheet.dart',
      ).readAsStringSync();

      // `isDismissible` and `enableDrag` govern the barrier and the handle;
      // neither stops Android's back button or back gesture from popping the
      // route out from under a running multi-gigabyte copy.
      expect(source, contains('PopScope'));
      expect(source, contains('canPop: !_importing'));
    });
  });

  group('the recording pipeline is unchanged', () {
    test('there is exactly one owner of the platform position stream', () {
      final owners = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .where((f) {
            final code = f
                .readAsStringSync()
                .split('\n')
                .where((line) => !line.trimLeft().startsWith('///'))
                .join('\n');
            return code.contains('Geolocator.getPositionStream');
          })
          .map((f) => f.path)
          .toList();

      // Fixing Android must not have introduced a second GPS pipeline.
      expect(owners, ['lib/services/location_service.dart']);
    });

    test('pressing Start still asks for permission and a fix', () {
      final source = File(
        'lib/screens/home/home_screen.dart',
      ).readAsStringSync();

      final body = source.substring(
        source.indexOf('Future<void> _startTracking('),
        source.indexOf('Future<void> _offerRecovery('),
      );

      // Location stops gating *launch*; it still gates recording, which is
      // the one thing that genuinely cannot proceed without it.
      expect(body, contains('prepareForTracking'));
      expect(body, contains('getCurrentLocation'));
      expect(body, contains('Location permission required'));
    });
  });
}
