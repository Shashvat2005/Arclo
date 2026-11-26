import 'dart:math' as math;

import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/enums/navigation_page.dart';
import 'package:car_tracker/screens/home/home_mode.dart';
import 'package:car_tracker/screens/home/widgets/home_mode_selector.dart';
import 'package:car_tracker/screens/main_navigation/widgets/spring_nav_bar.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// WCAG relative luminance.
double _luminance(Color c) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

/// WCAG contrast ratio between two opaque colours.
double contrastRatio(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

/// The control's backing as it actually paints, over a map of [under].
///
/// The backing is translucent, so its contrast depends on what the tiles put
/// behind it. Black and white are the two worst cases a real map produces.
Color composited(Color background, Color under) =>
    Color.alphaBlend(background, under);

const worstCases = [Colors.white, Colors.black];

Future<MapSettingsService> serviceFor(
  MapProviderKind kind, [
  MapStyle style = MapStyle.standard,
  bool withKey = true,
]) async {
  final service = MapSettingsService.withStore(InMemorySettingsStore());
  await service.load();
  if (withKey) await service.setMapTilerKey('k');
  await service.setKind(kind);
  await service.setStyle(style);
  return service;
}

void main() {
  group('what the map is drawing', () {
    test('OpenStreetMap is a light surface', () {
      expect(
        MapProviders.resolve(kind: MapProviderKind.openStreetMap).surface,
        MapSurface.light,
      );
    });

    test('MapTiler styles report what they actually look like', () {
      MapSurface? surfaceOf(MapStyle style) => MapProviders.resolve(
        kind: MapProviderKind.maptiler,
        style: style,
        maptilerKey: 'k',
      ).surface;

      expect(surfaceOf(MapStyle.standard), MapSurface.light);
      expect(surfaceOf(MapStyle.outdoor), MapSurface.light);
      expect(surfaceOf(MapStyle.topographic), MapSurface.light);
      expect(surfaceOf(MapStyle.dark), MapSurface.dark);
      expect(surfaceOf(MapStyle.basicDark), MapSurface.dark);
      expect(surfaceOf(MapStyle.satellite), MapSurface.imagery);
      expect(surfaceOf(MapStyle.hybrid), MapSurface.imagery);
    });

    test('a custom server gets the treatment that survives anything', () {
      // Not because it draws photographs — because the app has no idea what
      // it draws, and guessing "light" would be a guess about someone else's
      // tile server.
      final config = MapProviders.resolve(
        kind: MapProviderKind.custom,
        custom: const CustomProviderSettings(
          tileUrl: 'https://tiles.example.com/{z}/{x}/{y}.png',
        ),
      );

      expect(config.surface, MapSurface.imagery);
    });

    test('a provider that cannot draw has no surface to adapt to', () {
      final config = MapProviders.resolve(kind: MapProviderKind.maptiler);

      expect(config.isUsable, isFalse);
      // Null, not a guess: the controls are sitting on the app's own
      // background, so the theme is the right thing to follow.
      expect(config.surface, isNull);
    });
  });

  group('the palette', () {
    test('is legible over the worst pixel each surface can produce', () {
      for (final surface in MapSurface.values) {
        final palette = MapControlPalette.forSurface(surface);

        for (final under in worstCases) {
          final backing = composited(palette.background, under);

          expect(
            contrastRatio(palette.foreground, backing),
            greaterThanOrEqualTo(4.5),
            reason: '${surface.name} foreground over $under',
          );
          expect(
            contrastRatio(palette.foregroundMuted, backing),
            greaterThanOrEqualTo(4.5),
            reason: '${surface.name} muted foreground over $under',
          );
        }
      }
    });

    test('a selected segment is legible too', () {
      for (final surface in MapSurface.values) {
        final palette = MapControlPalette.forSurface(surface);

        expect(
          contrastRatio(palette.selectedForeground, palette.selectedBackground),
          greaterThanOrEqualTo(4.5),
          reason: surface.name,
        );
      }
    });

    test('a disabled control stays readable', () {
      for (final surface in MapSurface.values) {
        final palette = MapControlPalette.forSurface(surface);
        final backing = composited(palette.background, Colors.white);

        // Lower than live content, deliberately — but still readable, which
        // fading to transparent over a photograph would not be.
        expect(
          contrastRatio(palette.disabledForeground, backing),
          greaterThanOrEqualTo(3.0),
          reason: surface.name,
        );
      }
    });

    test('the three surfaces are actually treated differently', () {
      final light = MapControlPalette.forSurface(MapSurface.light);
      final dark = MapControlPalette.forSurface(MapSurface.dark);
      final imagery = MapControlPalette.forSurface(MapSurface.imagery);

      expect(light.foreground, isNot(dark.foreground));
      expect(light.background, isNot(dark.background));
      expect(imagery.isOverImagery, isTrue);
      expect(light.isOverImagery, isFalse);
      expect(dark.isOverImagery, isFalse);
    });

    test('imagery gets a more solid backing than cartography', () {
      expect(
        MapControlPalette.forSurface(MapSurface.imagery).background.a,
        greaterThan(MapControlPalette.forSurface(MapSurface.dark).background.a),
      );
    });

    test('every colour comes from a token, not a literal', () {
      final tokens = <Color>[
        AppMapColors.surfaceOnLight,
        AppMapColors.surfaceOnDark,
        AppMapColors.textPrimaryOnLight,
        AppMapColors.textSecondaryOnLight,
        AppMapColors.textPrimaryOnDark,
        AppMapColors.textSecondaryOnDark,
        AppMapColors.borderOnLight,
        AppMapColors.borderOnDark,
        AppMapColors.selection,
        AppMapColors.selectionForeground,
        AppMapColors.controlShadow,
        AppMapColors.controlShadowStrong,
      ];

      /// Alpha is how strongly a token is applied, so compare the hue.
      bool isToken(Color c) =>
          tokens.any((t) => t.r == c.r && t.g == c.g && t.b == c.b);

      for (final surface in MapSurface.values) {
        final palette = MapControlPalette.forSurface(surface);

        for (final entry in {
          'background': palette.background,
          'selectedBackground': palette.selectedBackground,
          'foreground': palette.foreground,
          'foregroundMuted': palette.foregroundMuted,
          'selectedForeground': palette.selectedForeground,
          'border': palette.border,
          'shadow': palette.shadow,
        }.entries) {
          expect(
            isToken(entry.value),
            isTrue,
            reason: '${surface.name}.${entry.key} is not a design token',
          );
        }
      }
    });

    test('the app theme does not decide the treatment', () {
      // The whole point: a light app showing a dark map gets dark-map
      // controls, and the palette has no way to be told otherwise.
      expect(
        MapControlPalette.forSurface(MapSurface.dark),
        MapControlPalette.forSurface(MapSurface.dark),
      );
      expect(
        MapControlPalette.forTheme(Brightness.light).surface,
        MapSurface.light,
      );
      expect(
        MapControlPalette.forTheme(Brightness.dark).surface,
        MapSurface.dark,
      );
    });
  });

  group('the scope', () {
    Future<MapControlPalette> paletteUnder(
      WidgetTester tester,
      MapSettingsService settings, {
      Brightness brightness = Brightness.light,
    }) async {
      late MapControlPalette captured;

      // Torn down first: reusing the element tree across two pumps can leave
      // the Builder unrebuilt when only the theme changed, which would make
      // this assert against a stale capture.
      await tester.pumpWidget(const SizedBox.shrink());

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: MapContrastScope(
            settings: settings,
            child: Builder(
              builder: (context) {
                captured = MapControlPalette.of(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pump();

      return captured;
    }

    testWidgets('follows the provider, not the theme', (tester) async {
      final osm = await serviceFor(MapProviderKind.openStreetMap);

      // Dark app, light map: the controls belong to the map.
      final palette = await paletteUnder(
        tester,
        osm,
        brightness: Brightness.dark,
      );
      expect(palette.surface, MapSurface.light);
    });

    testWidgets('light app over satellite still gets imagery treatment', (
      tester,
    ) async {
      final satellite = await serviceFor(
        MapProviderKind.maptiler,
        MapStyle.satellite,
      );

      final palette = await paletteUnder(tester, satellite);
      expect(palette.surface, MapSurface.imagery);
      expect(palette.isOverImagery, isTrue);
    });

    testWidgets('falls back to the theme when no map is drawing', (
      tester,
    ) async {
      final broken = await serviceFor(
        MapProviderKind.maptiler,
        MapStyle.standard,
        false,
      );
      expect(broken.config.isUsable, isFalse);

      expect(
        (await paletteUnder(
          tester,
          broken,
          brightness: Brightness.dark,
        )).surface,
        MapSurface.dark,
      );
      expect(
        (await paletteUnder(
          tester,
          broken,
          brightness: Brightness.light,
        )).surface,
        MapSurface.light,
      );
    });

    testWidgets('re-tints when the style changes under an open map', (
      tester,
    ) async {
      final settings = await serviceFor(MapProviderKind.maptiler);
      final captured = <MapSurface>[];

      await tester.pumpWidget(
        MaterialApp(
          home: MapContrastScope(
            settings: settings,
            child: Builder(
              builder: (context) {
                captured.add(MapControlPalette.of(context).surface);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pump();

      await settings.setStyle(MapStyle.satellite);
      await tester.pump();

      expect(captured.first, MapSurface.light);
      expect(captured.last, MapSurface.imagery);
    });

    testWidgets('away from a map, controls keep their theme behaviour', (
      tester,
    ) async {
      // maybeOf is null with no scope, which is what lets these widgets be
      // used on ordinary screens without pretending there is a map.
      late MapControlPalette? maybe;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              maybe = MapControlPalette.maybeOf(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(maybe, isNull);
    });
  });

  group('the controls adapt', () {
    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      testWidgets(
        'navigation foreground follows the dark-mode map on $platform',
        (tester) async {
          final settings = await serviceFor(MapProviderKind.maptiler);
          addTearDown(settings.dispose);
          Future<void> pumpBar(Brightness brightness) => tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(platform: platform, brightness: brightness),
              home: Scaffold(
                body: Stack(
                  children: [
                    MapContrastScope(
                      settings: settings,
                      child: SpringNavBar(
                        currentPage: NavigationPage.home,
                        onTap: (_) {},
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );

          final isIOS = platform == TargetPlatform.iOS;
          final compass = find.byIcon(
            isIOS ? CupertinoIcons.compass : Icons.explore_outlined,
          );
          final home = find.byIcon(isIOS ? CupertinoIcons.map : Icons.map);
          final compassLabel = find.text('Compass');
          Color? colorOf(Finder icon) => tester.widget<Icon>(icon).color;
          Color? labelColor() =>
              tester.widget<Text>(compassLabel).style?.color ??
              DefaultTextStyle.of(tester.element(compassLabel)).style.color;

          await pumpBar(Brightness.dark);
          expect(colorOf(compass), AppColors.dark.textPrimary);
          expect(colorOf(home), AppColors.dark.brandPressed);
          expect(labelColor(), AppColors.dark.textPrimary);

          await settings.setStyle(MapStyle.dark);
          await tester.pumpAndSettle();
          expect(colorOf(compass), AppMapColors.textSecondaryOnDark);
          expect(colorOf(home), AppColors.dark.brand);
          expect(labelColor(), AppMapColors.textPrimaryOnDark);

          await settings.setStyle(MapStyle.satellite);
          await tester.pumpAndSettle();
          expect(colorOf(compass), AppColors.dark.textPrimary);
          expect(colorOf(home), AppColors.dark.brandPressed);
          expect(labelColor(), AppColors.dark.textPrimary);

          await pumpBar(Brightness.light);
          await tester.pumpAndSettle();
          expect(colorOf(compass), AppColors.light.textPrimary);
          expect(colorOf(home), AppColors.light.brand);
          expect(labelColor(), AppColors.light.textPrimary);
        },
      );
    }

    Future<void> pumpControls(
      WidgetTester tester,
      MapSettingsService settings, {
      Brightness brightness = Brightness.light,
    }) async {
      tester.view.physicalSize = const Size(390 * 3, 900 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const SizedBox.shrink());

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Scaffold(
            body: MapContrastScope(
              settings: settings,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HomeModeSelector(mode: HomeMode.tracker, onChanged: (_) {}),
                  MapFloatButton(
                    icon: const Icon(Icons.my_location_rounded),
                    semanticLabel: 'Recentre',
                    onPressed: () {},
                  ),
                  StatsCardItem(
                    label: 'Speed',
                    value: '42.0 km/h',
                    isDark: brightness == Brightness.dark,
                    icon: Icons.speed_rounded,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    /// The colour a piece of text is actually painted in.
    Color colourOf(WidgetTester tester, String text) =>
        tester.widget<Text>(find.text(text)).style!.color!;

    testWidgets('the stats card text follows the map, not the theme', (
      tester,
    ) async {
      // Light app throughout; only the map changes.
      await pumpControls(
        tester,
        await serviceFor(MapProviderKind.openStreetMap),
      );
      final overDay = colourOf(tester, '42.0 km/h');

      await pumpControls(
        tester,
        await serviceFor(MapProviderKind.maptiler, MapStyle.satellite),
      );
      final overImagery = colourOf(tester, '42.0 km/h');

      expect(overDay, isNot(overImagery));
      expect(overImagery, AppMapColors.textPrimaryOnDark);
    });

    testWidgets('the smallest label survives imagery too', (tester) async {
      await pumpControls(
        tester,
        await serviceFor(MapProviderKind.maptiler, MapStyle.hybrid),
      );

      // The label is the first thing to disappear over a busy map.
      expect(colourOf(tester, 'Speed'), AppMapColors.textSecondaryOnDark);
    });

    testWidgets('the recentre button is legible over every provider', (
      tester,
    ) async {
      for (final settings in [
        await serviceFor(MapProviderKind.openStreetMap),
        await serviceFor(MapProviderKind.maptiler, MapStyle.dark),
        await serviceFor(MapProviderKind.maptiler, MapStyle.satellite),
        await serviceFor(MapProviderKind.custom),
      ]) {
        await pumpControls(tester, settings);

        final surface = settings.config.surface ?? MapSurface.light;
        final palette = MapControlPalette.forSurface(surface);

        final icon = tester.widget<Icon>(
          find.byIcon(Icons.my_location_rounded),
        );
        // IconTheme carries the colour down; the Icon itself leaves it null.
        final theme = IconTheme.of(
          tester.element(find.byIcon(Icons.my_location_rounded)),
        );

        expect(
          icon.color ?? theme.color,
          palette.foreground,
          reason: settings.config.name,
        );
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('a dark app over a light map gets dark content', (
      tester,
    ) async {
      await pumpControls(
        tester,
        await serviceFor(MapProviderKind.openStreetMap),
        brightness: Brightness.dark,
      );

      // White-on-white is the bug this whole layer exists to prevent.
      expect(colourOf(tester, '42.0 km/h'), AppMapColors.textPrimaryOnLight);
    });
  });
}
