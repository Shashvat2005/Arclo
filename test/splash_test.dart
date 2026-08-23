import 'package:car_tracker/database/database_helper.dart';
import 'package:car_tracker/design/app_theme.dart';
import 'package:car_tracker/design/brand/arclo_brand.dart';
import 'package:car_tracker/design/brand/trace_mark.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/screens/landing/landing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

import 'support/fake_platform_location.dart';
import 'support/test_database.dart';

/// Pumps the splash at a given size, text scale and brightness.
///
/// `onReady` is supplied so the screen never pushes the shell: this file is
/// about the brand moment, and building the whole app behind it would make
/// every assertion here depend on Home.
Future<void> pumpSplash(
  WidgetTester tester, {
  double width = 390,
  double height = 844,
  double scale = 1.0,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = Size(width * 3, height * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      theme: brightness == Brightness.dark ? AppTheme.dark() : AppTheme.light(),
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: child!,
      ),
      home: SplashScreen(onReady: () {}),
    ),
  );
  await tester.pump();
}

/// Advances through the whole entrance without settling.
///
/// `pumpAndSettle` cannot be used: the progress line repeats forever while the
/// app is still working, so the tree never reaches a quiescent state.
Future<void> playEntrance(WidgetTester tester) async {
  for (var i = 0; i < 24; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await useIsolatedDatabase('splash');

    // Opened here, outside the fake-async zone a widget test runs in. The
    // splash awaits the database on its way to Ready, and a real sqflite open
    // started under the fake clock never resolves — it would sit pending for
    // the rest of the file and surface as a later test timing out.
    await DatabaseHelper.instance.database;
  });

  setUp(() {
    // The splash asks for a fix. Without a fake the real plugin is missing and
    // the request throws — which the screen swallows, but the test would then
    // be exercising the error path rather than the normal one.
    GeolocatorPlatform.instance = FakeGeolocator();
  });

  group('the brand moment', () {
    testWidgets('shows the mark, the name and the tagline', (tester) async {
      await pumpSplash(tester);
      await playEntrance(tester);

      expect(find.byType(TraceMark), findsOneWidget);
      expect(find.text(Arclo.name), findsOneWidget);
      expect(find.text(Arclo.tagline), findsOneWidget);
    });

    testWidgets('none of the old identities survive', (tester) async {
      await pumpSplash(tester);
      await playEntrance(tester);

      // The screen shipped with a third product name of its own, which is
      // exactly the drift the brand constants exist to prevent.
      for (final ghost in const [
        'Log It - The Route Logger',
        'Record • Explore • Analyze',
        'Car Tracker',
        'car_tracker',
      ]) {
        expect(find.text(ghost), findsNothing, reason: '$ghost is still here');
      }
    });

    testWidgets('the lockup reads as one thing to a screen reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpSplash(tester);
      await playEntrance(tester);

      // Not "arc, Arclo, every drive drawn" — one label, the product's name.
      expect(
        find.bySemanticsLabel('${Arclo.name}. ${Arclo.tagline}'),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('the entrance', () {
    testWidgets('is staged rather than appearing all at once', (tester) async {
      await pumpSplash(tester);

      double opacityOf(Finder finder) {
        final widget = tester.widget<Opacity>(
          find.ancestor(of: finder, matching: find.byType(Opacity)).first,
        );
        return widget.opacity;
      }

      // A little way in: the name has begun, the tagline has not.
      await tester.pump(const Duration(milliseconds: 380));
      final nameEarly = opacityOf(find.text(Arclo.name));
      final taglineEarly = opacityOf(find.text(Arclo.tagline));

      expect(nameEarly, greaterThan(taglineEarly));
      expect(taglineEarly, lessThan(1.0));

      // By the end both have arrived.
      await playEntrance(tester);
      expect(opacityOf(find.text(Arclo.name)), 1.0);
      expect(opacityOf(find.text(Arclo.tagline)), 1.0);
    });

    testWidgets('the arc traces rather than being drawn at once', (
      tester,
    ) async {
      await pumpSplash(tester);

      double reveal() =>
          tester.widget<TraceMark>(find.byType(TraceMark)).reveal;

      await tester.pump(const Duration(milliseconds: 200));
      final early = reveal();

      await tester.pump(const Duration(milliseconds: 250));
      final later = reveal();

      expect(early, greaterThan(0.0));
      expect(later, greaterThan(early));

      await playEntrance(tester);
      expect(reveal(), 1.0);
    });

    testWidgets('reduced motion gets the finished composition', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: child!,
          ),
          home: SplashScreen(onReady: () {}),
        ),
      );
      await tester.pump();

      // Immediately complete on the first frame — not a faster version of the
      // same movement, no trace, no scale-in.
      expect(tester.widget<TraceMark>(find.byType(TraceMark)).reveal, 1.0);
      expect(find.text(Arclo.name), findsOneWidget);
      expect(find.text(Arclo.tagline), findsOneWidget);

      // And nothing is left animating.
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });

  group('what the progress line claims', () {
    testWidgets('names only work that is really happening', (tester) async {
      await pumpSplash(tester);
      await playEntrance(tester);

      // main() opened the database and loaded every setting before the first
      // frame, so a line saying otherwise would be theatre.
      for (final theatre in const [
        'Initializing Database...',
        'Loading Maps...',
        'Preparing GPS...',
      ]) {
        expect(find.text(theatre), findsNothing);
      }
    });

    testWidgets('reaches Ready and stops', (tester) async {
      var ready = false;
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      // The screen awaits the database on its way to Ready. Real sqflite
      // resolves on real time, which a widget test's fake clock never
      // advances, so the two are alternated: runAsync lets the I/O finish,
      // pump drives the animation and the frames.
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: SplashScreen(onReady: () => ready = true),
          ),
        );
      });

      for (var i = 0; i < 40 && !ready; i++) {
        await tester.pump(const Duration(milliseconds: 60));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }

      expect(ready, isTrue, reason: 'the splash never finished');
    });

    testWidgets('shows no percentage it has not measured', (tester) async {
      await pumpSplash(tester);
      await tester.pump(const Duration(milliseconds: 200));

      // A permission prompt and a GPS fix do not report progress. The old
      // screen filled a bar over three seconds regardless of the actual work.
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('%'), findsNothing);
    });
  });

  group('it holds up at every size', () {
    for (final width in [320.0, 390.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets('${width.toInt()}pt at ${scale}x does not overflow', (
          tester,
        ) async {
          // A short device as well as a narrow one: 320x568 with 2x text is
          // the tightest combination the splash has to survive.
          await pumpSplash(
            tester,
            width: width,
            height: width == 320 ? 568 : 844,
            scale: scale,
          );
          await playEntrance(tester);

          expect(tester.takeException(), isNull);
          expect(find.text(Arclo.name), findsOneWidget);
          expect(find.text(Arclo.tagline), findsOneWidget);

          // The mark stays square and stays on screen.
          final mark = tester.getRect(find.byType(TraceMark));
          expect(mark.width, closeTo(mark.height, 0.01));
          expect(mark.left, greaterThanOrEqualTo(0));
          expect(mark.right, lessThanOrEqualTo(width));
        });
      }
    }

    testWidgets('the mark yields height before the type does', (tester) async {
      await pumpSplash(tester, width: 320, height: 568, scale: 2.0);
      await playEntrance(tester);
      final tight = tester.getRect(find.byType(TraceMark)).width;

      await pumpSplash(tester, width: 390, height: 844, scale: 1.0);
      await playEntrance(tester);
      final roomy = tester.getRect(find.byType(TraceMark)).width;

      expect(tight, lessThan(roomy));
    });
  });

  group('both themes', () {
    for (final brightness in Brightness.values) {
      testWidgets('${brightness.name} draws on its own background', (
        tester,
      ) async {
        await pumpSplash(tester, brightness: brightness);
        await playEntrance(tester);

        final context = tester.element(find.byType(TraceMark));
        final colors = AppColors.of(context);

        // The splash background is the app's background, not a colour of its
        // own — which is what makes it feel like the same application as Home.
        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(scaffold.backgroundColor, colors.background);

        // And the mark takes the palette rather than a fixed pair of colours.
        final mark = tester.widget<TraceMark>(find.byType(TraceMark));
        expect(mark.trackColor, isNull);
        expect(mark.nodeColor, isNull);
      });
    }

    test('the two palettes are genuinely different', () {
      // Not an inversion of one another: each is its own set of tokens, and
      // the test above pins the splash to whichever is in effect.
      expect(AppColors.light.background, isNot(AppColors.dark.background));
      expect(AppColors.light.textPrimary, isNot(AppColors.dark.textPrimary));
      expect(AppColors.light.brand, isNot(AppColors.dark.brand));
    });
  });
}
