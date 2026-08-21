import 'dart:async';

import 'package:car_tracker/screens/compass/compass_screen.dart';
import 'package:car_tracker/screens/home/widgets/compass_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:geolocator/geolocator.dart';

import 'support/fake_platform_location.dart';

/// Feeds the screen the headings a magnetometer would.
late StreamController<double> headings;

Future<void> pumpCompass(
  WidgetTester tester, {
  double scale = 1.0,
  Brightness brightness = Brightness.light,
  bool reduceMotion = false,
  double width = 390,
}) async {
  tester.view.physicalSize = Size(width * 3, 1000 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: reduceMotion,
          textScaler: TextScaler.linear(scale),
        ),
        child: child!,
      ),
      home: CompassScreen(headingStream: headings.stream),
    ),
  );
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => headings = StreamController<double>.broadcast());
  tearDown(() => headings.close());

  /// Feeds enough readings to settle the smoothing on a value.
  ///
  /// The service drops repeats, so the readings walk in from the current
  /// heading rather than repeating the target: that is also what the
  /// magnetometer does, and it exercises the smoothing rather than skipping it.
  Future<void> settleHeading(WidgetTester tester, double heading) async {
    for (var i = 0; i < 80; i++) {
      headings.add(heading);
      await tester.pump();
    }
  }

  group('before a heading arrives', () {
    testWidgets('it says so rather than showing a false north', (tester) async {
      await pumpCompass(tester);

      expect(find.text('Compass'), findsOneWidget);
      expect(find.text('No heading yet'), findsOneWidget);
      // No dial, because there is nothing to point it at.
      expect(find.byType(CompassWidget), findsNothing);
    });
  });

  group('with a heading', () {
    testWidgets('the dial appears and the degrees are read out', (
      tester,
    ) async {
      await pumpCompass(tester);
      await settleHeading(tester, 90);

      expect(find.byType(CompassWidget), findsOneWidget);
      expect(find.text('90°'), findsOneWidget);
      expect(find.text('East'), findsOneWidget);
    });

    testWidgets('the cardinal points are drawn around the dial', (
      tester,
    ) async {
      await pumpCompass(tester);
      await settleHeading(tester, 0);

      for (final point in ['N', 'E', 'S', 'W']) {
        expect(find.text(point), findsOneWidget, reason: point);
      }
    });

    testWidgets('the readout follows the phone', (tester) async {
      await pumpCompass(tester);
      await settleHeading(tester, 0);
      expect(find.text('North'), findsOneWidget);

      await settleHeading(tester, 180);
      expect(find.text('180°'), findsOneWidget);
      expect(find.text('South'), findsOneWidget);
    });

    testWidgets('every octant is named', (tester) async {
      // Pure mapping, checked at the boundaries where an off-by-one would show.
      const expectations = <(double, String)>[
        (0, 'North'),
        (44, 'Northeast'),
        (90, 'East'),
        (135, 'Southeast'),
        (180, 'South'),
        (225, 'Southwest'),
        (270, 'West'),
        (315, 'Northwest'),
        (350, 'North'),
      ];

      for (final (heading, name) in expectations) {
        expect(
          CompassScreenState.cardinalFor(heading),
          name,
          reason: '$heading',
        );
      }
    });

    testWidgets('it announces the heading and direction once', (tester) async {
      await pumpCompass(tester);
      await settleHeading(tester, 90);

      expect(
        find.bySemanticsLabel(RegExp('Compass, 90 degrees, East')),
        findsOneWidget,
      );
    });
  });

  group('presentation', () {
    for (final brightness in Brightness.values) {
      testWidgets('renders in ${brightness.name} mode', (tester) async {
        await pumpCompass(tester, brightness: brightness);
        await settleHeading(tester, 120);

        expect(tester.takeException(), isNull);
        expect(find.byType(CompassWidget), findsOneWidget);
      });
    }

    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('no overflow at ${scale}x on a narrow phone', (tester) async {
        await pumpCompass(tester, scale: scale, width: 320);
        await settleHeading(tester, 275);

        expect(tester.takeException(), isNull);
        expect(find.text('275°'), findsOneWidget);
      });
    }

    testWidgets('Reduce Motion does not stop it working', (tester) async {
      await pumpCompass(tester, reduceMotion: true);
      await settleHeading(tester, 45);

      expect(tester.takeException(), isNull);
      expect(find.text('45°'), findsOneWidget);
      expect(find.text('Northeast'), findsOneWidget);
    });
  });

  group('it is not a map', () {
    testWidgets('and opens no location stream of its own', (tester) async {
      final geolocator = FakeGeolocator();
      GeolocatorPlatform.instance = geolocator;
      addTearDown(geolocator.close);

      await pumpCompass(tester);
      await settleHeading(tester, 90);

      // Heading comes from the magnetometer; a compass needs no GPS, and
      // opening one here would cost battery for nothing.
      expect(geolocator.streamRequests, 0);
      expect(geolocator.activeListeners, 0);
    });
  });
}
