import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:flutter/material.dart';

/// How a control floating over the map should paint itself.
///
/// One place decides this, rather than every widget re-deriving it from
/// `Theme.of(context).brightness` — which is the wrong question anyway. The
/// app's theme and the map's appearance are independent: a light app can be
/// showing satellite imagery, and a dark app can be showing a light map. What
/// a control needs to know is what is directly behind it.
///
/// Colours come from [AppColorsData]; the only literals here are alpha values,
/// which are how strongly a token is applied rather than a colour of their own.
@immutable
class MapControlPalette {
  const MapControlPalette({
    required this.surface,
    required this.background,
    required this.selectedBackground,
    required this.foreground,
    required this.foregroundMuted,
    required this.selectedForeground,
    required this.border,
    required this.shadow,
    required this.isOverImagery,
  });

  /// What the map is painting underneath.
  final MapSurface surface;

  /// The control's own backing.
  final Color background;

  /// Backing for a selected segment or an active toggle.
  final Color selectedBackground;

  /// Icon and primary label colour.
  final Color foreground;

  /// Secondary labels: unselected segments, units, captions.
  final Color foregroundMuted;

  /// Content on top of [selectedBackground].
  final Color selectedForeground;

  final Color border;
  final Color shadow;

  /// True where the background behind the control is unpredictable, so it
  /// needs a real backing rather than a hint of one.
  final bool isOverImagery;

  Color get vehicleMarkerColor => switch (surface) {
    MapSurface.light => AppMapColors.vehicleMarkerOnLight,
    MapSurface.dark => AppMapColors.vehicleMarkerOnDark,
    MapSurface.imagery => AppMapColors.vehicleMarkerOnImagery,
  };

  /// Resolves the treatment for one map surface.
  ///
  /// The rule in one line: content colour is chosen to contrast with the map,
  /// not with the app. Over imagery neither choice is safe on its own — a
  /// white roof and a black lake can sit under the same button — so the
  /// backing carries the contrast instead, and the content follows it.
  factory MapControlPalette.forSurface(MapSurface surface) {
    switch (surface) {
      case MapSurface.light:
        return MapControlPalette(
          surface: surface,
          // Translucent enough to read as glass over pale cartography, opaque
          // enough that a dark label never lands on a dark road.
          background: AppMapColors.surfaceOnLight.withValues(alpha: 0.88),
          selectedBackground: AppMapColors.selection,
          foreground: AppMapColors.textPrimaryOnLight,
          foregroundMuted: AppMapColors.textSecondaryOnLight,
          selectedForeground: AppMapColors.selectionForeground,
          border: AppMapColors.borderOnLight,
          shadow: AppMapColors.controlShadow,
          isOverImagery: false,
        );

      case MapSurface.dark:
        return MapControlPalette(
          surface: surface,
          background: AppMapColors.surfaceOnDark.withValues(alpha: 0.88),
          selectedBackground: AppMapColors.selection,
          foreground: AppMapColors.textPrimaryOnDark,
          foregroundMuted: AppMapColors.textSecondaryOnDark,
          selectedForeground: AppMapColors.selectionForeground,
          border: AppMapColors.borderOnDark,
          shadow: AppMapColors.controlShadow,
          isOverImagery: false,
        );

      case MapSurface.imagery:
        // A deliberately committed treatment, and the same one in both
        // themes: imagery does not get lighter because the app does. The
        // backing is opaque enough to guarantee the contrast, and stays the
        // control's existing size and shape rather than growing into a slab
        // over the photograph.
        return MapControlPalette(
          surface: surface,
          background: AppMapColors.surfaceOnDark.withValues(alpha: 0.94),
          selectedBackground: AppMapColors.selection,
          foreground: AppMapColors.textPrimaryOnDark,
          foregroundMuted: AppMapColors.textSecondaryOnDark,
          selectedForeground: AppMapColors.selectionForeground,
          border: AppMapColors.borderOnDark,
          shadow: AppMapColors.controlShadowStrong,
          isOverImagery: true,
        );
    }
  }

  /// The treatment for a screen with no map behind it, or a map that failed
  /// to draw: the app's own background is what the controls sit on, so the
  /// theme is the right thing to follow after all.
  factory MapControlPalette.forTheme(Brightness themeBrightness) {
    return MapControlPalette.forSurface(
      themeBrightness == Brightness.dark ? MapSurface.dark : MapSurface.light,
    );
  }

  /// The palette in effect, or the theme's own when no [MapContrastScope]
  /// wraps this widget.
  ///
  /// Never throws: plenty of these controls are also used away from a map, and
  /// one that is should keep working rather than assert.
  static MapControlPalette of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_MapContrastData>();
    if (scope != null) return scope.palette;

    return MapControlPalette.forTheme(Theme.of(context).brightness);
  }

  /// Null when no scope is present, for callers that want to keep their
  /// existing behaviour rather than adopt a fallback.
  static MapControlPalette? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_MapContrastData>()?.palette;

  @override
  bool operator ==(Object other) =>
      other is MapControlPalette && other.surface == surface;

  /// Every field is a pure function of [surface], so it alone identifies a
  /// palette.
  @override
  int get hashCode => surface.hashCode;

  /// A disabled control: still legible, visibly not actionable.
  ///
  /// Fades toward the backing rather than to transparent, because transparent
  /// over imagery means "whatever the photograph happens to be".
  Color get disabledForeground =>
      Color.alphaBlend(foreground.withValues(alpha: 0.45), background);
}

/// Publishes the current map's contrast treatment to everything beneath it.
///
/// Rebuilds when the provider or style changes, so switching to Satellite in
/// Settings re-tints the controls on an open map without the screen holding
/// the map having to know anything about tiles.
class MapContrastScope extends StatelessWidget {
  const MapContrastScope({super.key, required this.child, this.settings});

  final Widget child;

  /// Overridable for tests; production uses the singleton.
  final MapSettingsService? settings;

  static Color vehicleMarkerColorOf(BuildContext context) {
    final data = context.dependOnInheritedWidgetOfExactType<_MapContrastData>();
    return data?.vehicleMarkerColor ??
        MapControlPalette.of(context).vehicleMarkerColor;
  }

  @override
  Widget build(BuildContext context) {
    final service = settings ?? MapSettingsService.instance;

    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final surface = service.config.surface;
        final palette = surface == null
            ? MapControlPalette.forTheme(Theme.of(context).brightness)
            : MapControlPalette.forSurface(surface);

        return _MapContrastData(
          // No tiles means no map surface, so the app's own background is what
          // the controls actually sit on and the theme is right after all.
          palette: palette,
          vehicleMarkerColor:
              service.vehicleMarkerColor ?? palette.vehicleMarkerColor,
          child: child,
        );
      },
    );
  }
}

class _MapContrastData extends InheritedWidget {
  const _MapContrastData({
    required this.palette,
    required this.vehicleMarkerColor,
    required super.child,
  });

  final MapControlPalette palette;
  final Color vehicleMarkerColor;

  @override
  bool updateShouldNotify(_MapContrastData oldWidget) =>
      oldWidget.palette != palette ||
      oldWidget.vehicleMarkerColor != vehicleMarkerColor;
}
