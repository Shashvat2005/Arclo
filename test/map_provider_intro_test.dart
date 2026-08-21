import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/screens/settings/widgets/map_provider_intro.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

late MapSettingsService settings;

/// How many times the offer was actually invoked, so a test can tell "shown
/// once" apart from "shown and dismissed instantly".
int attempts = 0;

/// A screen that makes the offer the way a cold start does: once the first
/// frame is up, not during build.
Future<void> pumpLaunch(WidgetTester tester, {double scale = 1.0}) async {
  tester.view.physicalSize = const Size(390 * 3, 1200 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  // A relaunch has to tear the old tree down first, or the Navigator is
  // reused and any route still open survives into the "new" launch — which
  // would make the once-only assertions pass for the wrong reason.
  await tester.pumpWidget(const SizedBox.shrink());

  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: child!,
      ),
      home: Builder(
        builder: (context) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            attempts++;
            showMapProviderIntro(context, settings: settings);
          });
          return const Scaffold(body: Center(child: Text('Map')));
        },
      ),
    ),
  );

  await settle(tester);
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    attempts = 0;
    settings = MapSettingsService.withStore(InMemorySettingsStore());
    await settings.load();
  });

  group('the first launch', () {
    testWidgets('offers MapTiler without demanding it', (tester) async {
      await pumpLaunch(tester);

      expect(find.byType(MapProviderIntroSheet), findsOneWidget);

      // Both halves of the message have to be there: the map already works,
      // and the key is optional.
      expect(find.textContaining('OpenStreetMap'), findsWidgets);
      expect(find.textContaining('no account or API key'), findsWidgets);
      expect(find.textContaining('optional'), findsWidgets);

      // And an unmistakable way out.
      expect(find.text('Not Now'), findsOneWidget);
    });

    testWidgets('never blocks the app behind it', (tester) async {
      await pumpLaunch(tester);

      // The screen underneath is already built and already drawing a map.
      expect(find.text('Map'), findsOneWidget);
      expect(settings.config.isUsable, isTrue);
    });

    testWidgets('skipping leaves OpenStreetMap drawing', (tester) async {
      await pumpLaunch(tester);
      await tapAndSettle(tester, find.text('Not Now'));

      expect(find.byType(MapProviderIntroSheet), findsNothing);
      expect(settings.kind, MapProviderKind.openStreetMap);
      expect(settings.config.isUsable, isTrue);
      expect(settings.hasStoredMapTilerKey, isFalse);
    });

    testWidgets('dismissing by the barrier counts as skipping', (tester) async {
      await pumpLaunch(tester);

      // Outside the sheet, which sits at the bottom of the screen.
      await tester.tapAt(const Offset(20, 20));
      await settle(tester);

      expect(find.byType(MapProviderIntroSheet), findsNothing);
      expect(settings.kind, MapProviderKind.openStreetMap);
      expect(settings.hasSeenProviderIntro, isTrue);
    });
  });

  group('every launch after the first', () {
    testWidgets('does not ask again once the offer has been made', (
      tester,
    ) async {
      await pumpLaunch(tester);
      await tapAndSettle(tester, find.text('Not Now'));

      // A second cold start over the same stored settings.
      await pumpLaunch(tester);

      expect(attempts, 2, reason: 'the second launch really did try');
      expect(find.byType(MapProviderIntroSheet), findsNothing);
    });

    testWidgets('does not ask again even if the first was never answered', (
      tester,
    ) async {
      // Killed with the sheet still open: it was still seen.
      await pumpLaunch(tester);
      expect(find.byType(MapProviderIntroSheet), findsOneWidget);

      await pumpLaunch(tester);

      expect(find.byType(MapProviderIntroSheet), findsNothing);
    });

    testWidgets('a stored provider is never disturbed by the offer', (
      tester,
    ) async {
      await settings.setKind(MapProviderKind.custom);
      await settings.setCustom(
        const CustomProviderSettings(
          tileUrl: 'https://tiles.example.com/{z}/{x}/{y}.png',
        ),
      );

      await pumpLaunch(tester);
      await tapAndSettle(tester, find.text('Not Now'));

      expect(settings.kind, MapProviderKind.custom);
      expect(settings.config.isUsable, isTrue);
    });
  });

  group('accepting the offer', () {
    testWidgets('asks for the key with the field already obscured', (
      tester,
    ) async {
      await pumpLaunch(tester);
      await tapAndSettle(tester, find.text('Add a MapTiler Key'));

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.obscureText, isTrue);
      expect(field.controller!.text, isEmpty);
    });

    testWidgets('a saved key switches the provider over', (tester) async {
      await pumpLaunch(tester);
      await tapAndSettle(tester, find.text('Add a MapTiler Key'));

      await tester.enterText(find.byType(TextField), 'a-key');
      await tapAndSettle(tester, find.text('Save'));

      expect(settings.kind, MapProviderKind.maptiler);
      expect(settings.hasStoredMapTilerKey, isTrue);
      expect(settings.config.isUsable, isTrue);
    });

    testWidgets('backing out of the key field keeps the working map', (
      tester,
    ) async {
      await pumpLaunch(tester);
      await tapAndSettle(tester, find.text('Add a MapTiler Key'));
      await tapAndSettle(tester, find.text('Cancel'));

      // Selecting MapTiler here would have traded a map for an explanation.
      expect(settings.kind, MapProviderKind.openStreetMap);
      expect(settings.config.isUsable, isTrue);
    });

    testWidgets('an empty key is not treated as a key', (tester) async {
      await pumpLaunch(tester);
      await tapAndSettle(tester, find.text('Add a MapTiler Key'));
      await tapAndSettle(tester, find.text('Save'));

      expect(settings.hasStoredMapTilerKey, isFalse);
      expect(settings.kind, MapProviderKind.openStreetMap);
    });
  });

  for (final scale in [1.3, 2.0]) {
    testWidgets('the offer does not overflow at ${scale}x', (tester) async {
      await pumpLaunch(tester, scale: scale);

      expect(tester.takeException(), isNull);
      expect(find.text('Not Now'), findsOneWidget);
    });
  }
}
