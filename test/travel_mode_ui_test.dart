import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/screens/home/widgets/travel_mode_selector.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'package:flutter_test/flutter_test.dart';

TravelMode selected = TravelMode.car;
List<TravelMode> changes = [];

Future<void> pumpSelector(
  WidgetTester tester, {
  TravelMode mode = TravelMode.car,
  bool enabled = true,
  double scale = 1.0,
  double width = 390,
  Brightness brightness = Brightness.light,
  MapSettingsService? settings,
}) async {
  tester.view.physicalSize = Size(width * 3, 900 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  Widget selector = TravelModeSelector(
    mode: mode,
    enabled: enabled,
    onChanged: changes.add,
  );

  if (settings != null) {
    selector = MapContrastScope(settings: settings, child: selector);
  }

  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: child!,
      ),
      home: Scaffold(
        // Left-bounded the way Home bounds it, so the test sees the width the
        // control actually gets rather than the whole screen.
        body: Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 50, 62, 0),
            child: selector,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// What one segment declares to a screen reader.
///
/// Read off the [Semantics] widget rather than the rendered node: the node
/// matchers for this have been deprecated twice in recent Flutter versions,
/// and what is actually being asserted here is what the widget declares.
SemanticsProperties propertiesFor(WidgetTester tester, TravelMode mode) {
  return tester
      .widgetList<Semantics>(find.byType(Semantics))
      .map((widget) => widget.properties)
      .firstWhere(
        (properties) =>
            properties.label?.startsWith('Travel mode, ${mode.label},') ??
            false,
      );
}

void main() {
  setUp(() {
    changes = [];
    selected = TravelMode.car;
  });

  group('the selector', () {
    testWidgets('offers all four modes', (tester) async {
      await pumpSelector(tester);

      for (final mode in TravelMode.values) {
        expect(find.text(mode.shortLabel), findsOneWidget, reason: mode.name);
        expect(find.byIcon(mode.icon), findsOneWidget, reason: mode.name);
      }
    });

    testWidgets('uses icons rather than emoji', (tester) async {
      await pumpSelector(tester);

      // Every label is plain text; nothing renders a pictograph as a glyph.
      for (final mode in TravelMode.values) {
        final text = tester.widget<Text>(find.text(mode.shortLabel));
        expect(
          RegExp(
            r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]',
            unicode: true,
          ).hasMatch(text.data!),
          isFalse,
          reason: '${mode.name} label contains an emoji',
        );
      }
    });

    testWidgets('changing mode reports it once', (tester) async {
      await pumpSelector(tester);

      await tester.tap(find.text(TravelMode.walking.shortLabel));
      await tester.pump();

      expect(changes, [TravelMode.walking]);
    });

    testWidgets('tapping the mode already selected reports nothing', (
      tester,
    ) async {
      await pumpSelector(tester, mode: TravelMode.car);

      await tester.tap(find.text(TravelMode.car.shortLabel));
      await tester.pump();

      expect(changes, isEmpty);
    });

    testWidgets('stays a single row, not a tall block', (tester) async {
      await pumpSelector(tester);

      // A selector that pushes the map down is worse than no selector.
      expect(
        tester.getSize(find.byType(TravelModeSelector)).height,
        lessThanOrEqualTo(56),
      );
    });
  });

  group('accessibility', () {
    testWidgets('every mode announces its name and its state', (tester) async {
      await pumpSelector(tester, mode: TravelMode.car);

      expect(
        find.bySemanticsLabel('Travel mode, Car, selected'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Travel mode, Walking, not selected'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Travel mode, Cycling, not selected'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Travel mode, Train, not selected'),
        findsOneWidget,
      );
    });

    testWidgets('the four are one mutually exclusive group', (tester) async {
      await pumpSelector(tester);

      final car = propertiesFor(tester, TravelMode.car);
      expect(car.button, isTrue);
      expect(car.selected, isTrue);
      expect(car.inMutuallyExclusiveGroup, isTrue);

      final train = propertiesFor(tester, TravelMode.train);
      expect(train.selected, isFalse);
      expect(train.inMutuallyExclusiveGroup, isTrue);
    });

    testWidgets('selection does not rely on colour alone', (tester) async {
      await pumpSelector(tester, mode: TravelMode.cycling);

      // Weight, as well as the fill and the semantics flag.
      final chosen = tester.widget<Text>(
        find.text(TravelMode.cycling.shortLabel),
      );
      final other = tester.widget<Text>(find.text(TravelMode.car.shortLabel));

      expect(chosen.style!.fontWeight, FontWeight.w700);
      expect(other.style!.fontWeight, FontWeight.w500);
    });

    testWidgets('the group announces what it is', (tester) async {
      await pumpSelector(tester);
      expect(find.bySemanticsLabel('Travel mode'), findsOneWidget);
    });
  });

  /// The selector is no longer locked for the whole of a recording — a journey
  /// may be a walk, then a train, then a drive. It is disabled only in the two
  /// windows where the pipeline is being built or torn down, and Home swaps it
  /// for [ActiveTravelModeChip] once recording is under way.
  group('while the control is unavailable', () {
    testWidgets('the mode cannot be changed', (tester) async {
      await pumpSelector(tester, enabled: false);

      await tester.tap(find.text(TravelMode.train.shortLabel));
      await tester.pump();

      expect(changes, isEmpty);
    });

    testWidgets('and says why, rather than just failing to respond', (
      tester,
    ) async {
      await pumpSelector(tester, enabled: false);

      final walking = propertiesFor(tester, TravelMode.walking);
      expect(walking.enabled, isFalse);
      expect(walking.hint, isNotNull);
      expect(walking.hint, isNotEmpty);
    });

    testWidgets('the current mode is still legible', (tester) async {
      await pumpSelector(tester, mode: TravelMode.train, enabled: false);

      // Disabled, not hidden: the user still needs to see what this trip is
      // being recorded as.
      expect(find.text(TravelMode.train.shortLabel), findsOneWidget);
      expect(propertiesFor(tester, TravelMode.train).selected, isTrue);
    });
  });

  group('layout', () {
    for (final width in [320.0, 375.0, 430.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets('${width.toInt()}pt at ${scale}x does not overflow', (
          tester,
        ) async {
          await pumpSelector(tester, width: width, scale: scale);

          expect(tester.takeException(), isNull);

          // All four still present and inside the space Home gives it.
          for (final mode in TravelMode.values) {
            expect(find.byIcon(mode.icon), findsOneWidget, reason: mode.name);
          }

          final box = tester.getRect(find.byType(TravelModeSelector));
          expect(box.right, lessThanOrEqualTo(width - 62 + 1));
        });
      }
    }

    testWidgets('renders in dark mode', (tester) async {
      await pumpSelector(tester, brightness: Brightness.dark);
      expect(tester.takeException(), isNull);
      expect(find.byIcon(TravelMode.car.icon), findsOneWidget);
    });
  });

  group('over different maps', () {
    Future<MapSettingsService> serviceFor(
      MapProviderKind kind, [
      MapStyle style = MapStyle.standard,
    ]) async {
      final service = MapSettingsService.withStore(InMemorySettingsStore());
      await service.load();
      await service.setMapTilerKey('k');
      await service.setKind(kind);
      await service.setStyle(style);
      return service;
    }

    testWidgets('the selector works over every provider', (tester) async {
      for (final settings in [
        await serviceFor(MapProviderKind.openStreetMap),
        await serviceFor(MapProviderKind.maptiler, MapStyle.dark),
        await serviceFor(MapProviderKind.maptiler, MapStyle.satellite),
        await serviceFor(MapProviderKind.maptiler, MapStyle.hybrid),
        await serviceFor(MapProviderKind.custom),
      ]) {
        await pumpSelector(tester, settings: settings);

        expect(tester.takeException(), isNull);
        expect(find.byIcon(TravelMode.car.icon), findsOneWidget);
      }
    });

    testWidgets('it looks different over a night map than a day one', (
      tester,
    ) async {
      await pumpSelector(
        tester,
        settings: await serviceFor(MapProviderKind.openStreetMap),
      );
      final overDay = tester
          .widget<Icon>(find.byIcon(TravelMode.train.icon))
          .color;

      await pumpSelector(
        tester,
        settings: await serviceFor(MapProviderKind.maptiler, MapStyle.dark),
      );
      final overNight = tester
          .widget<Icon>(find.byIcon(TravelMode.train.icon))
          .color;

      expect(overDay, isNot(overNight));
    });
  });
}
