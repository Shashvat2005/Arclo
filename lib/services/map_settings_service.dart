import 'dart:async';
import 'dart:ui';

import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/core/offline/offline_map_selection.dart';
import 'package:car_tracker/models/offline_map.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

/// Which map source the app draws, and how it is configured.
///
/// Cached after the first read so a map widget can build a tile layer during a
/// frame without awaiting SQLite, matching how tracking settings work. Writes
/// update the cache and the database together, then notify so open maps
/// re-resolve their tiles without being rebuilt from above.
class MapSettingsService extends ChangeNotifier {
  MapSettingsService._(this._store);

  /// The app's settings, backed by the database.
  static final MapSettingsService instance = MapSettingsService._(
    const DatabaseSettingsStore(),
  );

  /// An isolated instance for tests, so they neither share state with the
  /// running app nor wait on SQLite.
  @visibleForTesting
  factory MapSettingsService.withStore(MapSettingsStore store) =>
      MapSettingsService._(store);

  final MapSettingsStore _store;

  static const String providerKey = 'map_provider';
  static const String styleKey = 'map_style';
  static const String maptilerKeyKey = 'map_maptiler_api_key';
  static const String customUrlKey = 'map_custom_tile_url';
  static const String customKeyKey = 'map_custom_api_key';
  static const String customNameKey = 'map_custom_name';
  static const String customAttributionKey = 'map_custom_attribution';
  static const String vehicleMarkerColorKey = 'map_vehicle_marker_color';

  /// Whether the one-time "you can add a MapTiler key" offer has been made.
  static const String introSeenKey = 'map_provider_intro_seen';

  static const String sourceModeKey = 'map_source_mode';
  static const String offlineMapKey = 'map_offline_map_id';

  /// OpenStreetMap until told otherwise: a fresh install draws a map on first
  /// launch with nothing configured and no account anywhere.
  MapProviderKind _kind = MapProviderKind.openStreetMap;
  MapStyle _style = MapStyle.standard;
  MapSourceMode _sourceMode = MapSourceMode.automatic;
  int? _offlineMapId;

  /// The offline maps the resolver may choose from.
  ///
  /// Pushed in rather than pulled: this service resolves what to draw and must
  /// stay synchronous for a build, and the offline registry is owned
  /// elsewhere. Empty until [setOfflineMaps] is called, which simply means no
  /// offline map is available yet — never an error.
  List<OfflineMap> _offlineMaps = const [];

  /// Where the map is looking, for coverage checks.
  LatLng? _location;

  /// The zoom the map is at, rounded, for coverage checks.
  ///
  /// Rounded on purpose. A continuous value would re-resolve the basemap on
  /// every frame of a pinch; an integer changes about twenty times in a
  /// session, and each change is a real question about which archive is the
  /// right one to be reading.
  int? _zoom;
  String _maptilerKey = '';
  CustomProviderSettings _custom = const CustomProviderSettings();
  Color? _vehicleMarkerColor;
  bool _loaded = false;

  bool _introSeen = false;

  /// The online provider. Still meaningful in offline mode: it is what
  /// Automatic goes back to when a connection returns.
  MapProviderKind get kind => _kind;

  /// When the app should use the network, and when the device.
  MapSourceMode get sourceMode => _sourceMode;

  /// The archive the user explicitly picked, or null for "choose for me".
  int? get preferredOfflineMapId => _offlineMapId;

  /// Whether any offline map is registered and usable.
  bool get hasOfflineMaps => _offlineMaps.any((map) => map.isUsable);

  /// The archive that would be drawn right now, if any.
  OfflineMap? get activeOfflineMap => OfflineMapSelection.choose(
    maps: _offlineMaps,
    location: _location,
    zoom: _zoom,
    preferredId: _offlineMapId,
  );

  /// The style in effect, which is the stored one unless the current provider
  /// cannot draw it. The raw preference is kept either way, so switching back
  /// to MapTiler restores the style chosen there.
  MapStyle get style => MapProviders.effectiveStyle(_kind, _style);

  /// The stored preference, whether or not the current provider honours it.
  MapStyle get storedStyle => _style;

  /// The styles the current provider can draw, for the Settings picker.
  List<MapStyle> get availableStyles => _kind.supportedStyles;

  CustomProviderSettings get custom => _custom;
  Color? get vehicleMarkerColor => _vehicleMarkerColor;

  /// Whether the first-launch MapTiler offer has already been shown.
  ///
  /// Persisted, so the prompt is a one-time offer rather than something that
  /// greets the user at every launch.
  bool get hasSeenProviderIntro => _introSeen;

  /// Whether a key has been entered in Settings, without handing it out.
  ///
  /// Callers need to know whether to show "Set" or "Not set"; none of them
  /// need the key itself, so the getter does not exist.
  bool get hasStoredMapTilerKey => _maptilerKey.isNotEmpty;

  /// Whether the build carries a key, so Settings can explain where the
  /// working key came from when the user has not entered one.
  bool get hasBuildTimeKey => MapProviders.buildTimeMapTilerKey.isNotEmpty;

  /// The MapTiler key, for the services that need to send it.
  ///
  /// Geocoding uses the same account as tiles, so it reads the same key
  /// rather than asking the user for a second copy of a string they already
  /// gave the app. Nothing in the UI calls this — Settings shows
  /// [hasStoredMapTilerKey] — and no caller may print it.
  String get mapTilerKeyForServices => _maptilerKey.trim().isNotEmpty
      ? _maptilerKey.trim()
      : MapProviders.buildTimeMapTilerKey.trim();

  bool get isLoaded => _loaded;

  /// The online provider as configured, whatever the current mode.
  ///
  /// Still meaningful offline: it is what Automatic uses where no archive
  /// reaches, and what Settings describes on the Provider row.
  MapProviderConfig get onlineConfig => MapProviders.resolve(
    kind: _kind,
    style: _style,
    custom: _custom,
    maptilerKey: _maptilerKey,
  );

  /// The tile source to draw right now.
  MapProviderConfig get config => switch (_sourceMode) {
    MapSourceMode.online => onlineConfig,
    MapSourceMode.offline => offlineConfig,
    MapSourceMode.automatic => _automatic,
  };

  /// Automatic, in full.
  ///
  /// An archive that covers where the map is looking wins outright, rather
  /// than sitting behind the network as a fallback. It is instant, it costs
  /// no data, and it already works when the signal drops — waiting for a
  /// request to fail before reading a file the user deliberately imported
  /// would be slower and worse in every case. The network is still there
  /// underneath: [offlineHasNetworkFallback] puts it behind the archive for
  /// the tiles the archive does not hold.
  ///
  /// When neither can draw, the message shown is the more useful of the two:
  /// an imported archive that does not reach here explains the blank map,
  /// while a provider that was never configured is the thing the user can
  /// actually go and fix.
  MapProviderConfig get _automatic {
    final offline = offlineConfig;
    if (offline.isUsable) {
      if (_isBelowFloorOf(offline)) {
        final online = onlineConfig;
        if (online.isUsable) return online;
      }
      return offline;
    }

    final online = onlineConfig;
    if (online.isUsable) return online;

    return hasOfflineMaps ? offline : online;
  }

  /// Whether the chosen archive is a vector one the map has zoomed out past.
  ///
  /// The raster and vector paths fill a zoom gap differently, because their
  /// renderers fail differently. A raster archive keeps its layer and lets
  /// [OfflineTileProvider.withNetworkFallback] answer the individual tiles it
  /// does not hold. The vector renderer has no such seam: below the archive's
  /// shallowest zoom it returns an empty tile, and the result is a blank
  /// world where Automatic is supposed to fill in. So Automatic swaps the
  /// whole basemap for the online one at those levels instead.
  ///
  /// Deliberately one-sided. Past the archive's *deepest* zoom the renderer
  /// re-draws the deepest tile's geometry at the larger scale, which stays
  /// sharp — unlike a stretched raster tile — so there is nothing to fix, and
  /// swapping the basemap mid-pinch would be a worse map, not a better one.
  @visibleForTesting
  bool get isBelowVectorFloor =>
      _sourceMode == MapSourceMode.automatic && _isBelowFloorOf(offlineConfig);

  bool _isBelowFloorOf(MapProviderConfig offline) {
    if (!offline.isVector || !offline.isUsable) return false;

    final zoom = _zoom;
    return zoom != null && zoom < offline.minZoom;
  }

  /// Whether an archive being drawn should have the network behind it.
  ///
  /// True only in Automatic. Offline-only means offline: a mode whose whole
  /// promise is "never uses data" must not quietly issue a request because a
  /// tile was missing.
  bool get offlineHasNetworkFallback =>
      _sourceMode == MapSourceMode.automatic && onlineConfig.isUsable;

  /// The deepest zoom the layer should ask the archive for.
  ///
  /// In Offline-only the archive's own maximum, so flutter_map scales its
  /// deepest tiles up instead of hiding the layer past that point. In
  /// Automatic the online provider's maximum, so zooming past what the
  /// archive holds hands those tiles to the network rather than stretching
  /// one tile across the screen.
  double get maxNativeZoom {
    if (!config.isOffline) return config.maxZoom;
    return offlineHasNetworkFallback ? onlineConfig.maxZoom : config.maxZoom;
  }

  /// The shallowest zoom the layer should ask the archive for.
  ///
  /// Zero in Automatic: a city archive that starts at z10 must not be asked
  /// for the whole world at z3, which would be thousands of tiles for one
  /// screen. The network draws those instead.
  double get minNativeZoom {
    if (!config.isOffline) return config.minZoom;
    return offlineHasNetworkFallback ? 0 : config.minZoom;
  }

  /// The offline configuration, whatever the current mode.
  ///
  /// Used directly in offline mode and as Automatic's fallback. Reports the
  /// specific reason when there is nothing to draw, because "no offline map
  /// imported" and "the map you chose doesn't reach here" send the user to
  /// two different places.
  MapProviderConfig get offlineConfig {
    final chosen = activeOfflineMap;

    if (chosen == null) {
      final anyUsable = _offlineMaps.any((map) => map.isUsable);

      // A vector archive sitting there with no compatible style is a
      // different problem from having no map at all, and it is one the user
      // can fix in two taps once they are told which it is.
      final awaitingStyle = _offlineMaps.any((map) => map.needsStyle);

      return MapProviders.resolve(
        kind: MapProviderKind.offline,
        offlineProblem: anyUsable
            ? MapProviderProblem.outsideOfflineCoverage
            : (awaitingStyle
                  ? MapProviderProblem.offlineMapNeedsStyle
                  : MapProviderProblem.noOfflineMap),
      );
    }

    return MapProviders.resolve(
      kind: MapProviderKind.offline,
      offlineMap: OfflineMapDescriptor(
        id: chosen.id!,
        name: chosen.name,
        content: chosen.content,
        // Resolved here rather than in the widget: which style applies is a
        // fact about the archive, and the map layer's job is to draw what it
        // is given.
        style: chosen.style,
        minZoom: (chosen.minZoom ?? 1).toDouble(),
        maxZoom: (chosen.maxZoom ?? 19).toDouble(),
      ),
    );
  }

  Future<void> load() async {
    // A stored provider always wins. Someone who already chose MapTiler or
    // set up a custom server keeps it; only an install that never chose gets
    // the new OpenStreetMap default.
    _kind = MapProviderKind.fromName(await _read(providerKey));
    _style = MapStyle.fromName(await _read(styleKey));
    _introSeen = (await _read(introSeenKey)) == 'true';
    _sourceMode = MapSourceMode.fromName(await _read(sourceModeKey));
    _offlineMapId = int.tryParse(await _read(offlineMapKey) ?? '');
    _maptilerKey = await _read(maptilerKeyKey) ?? '';
    final markerColor = int.tryParse(
      await _read(vehicleMarkerColorKey) ?? '',
      radix: 16,
    );
    _vehicleMarkerColor =
        markerColor != null && markerColor >= 0 && markerColor <= 0xffffff
        ? Color(0xff000000 | markerColor)
        : null;
    _custom = CustomProviderSettings(
      tileUrl: await _read(customUrlKey) ?? '',
      apiKey: await _read(customKeyKey) ?? '',
      name: await _read(customNameKey) ?? '',
      attribution: await _read(customAttributionKey) ?? '',
    );

    _loaded = true;
    notifyListeners();
  }

  Future<void> setSourceMode(MapSourceMode mode) async {
    if (_sourceMode == mode) return;
    _sourceMode = mode;
    notifyListeners();
    await _write(sourceModeKey, mode.name);
  }

  /// Pins a specific archive, or clears the pin with null.
  ///
  /// A pinned map is never silently swapped for another — see
  /// [OfflineMapSelection].
  Future<void> setPreferredOfflineMap(int? id) async {
    if (_offlineMapId == id) return;
    _offlineMapId = id;
    notifyListeners();
    await _write(offlineMapKey, id?.toString() ?? '');
  }

  /// Updates the archives the resolver may choose from.
  ///
  /// Called by whoever owns the registry. Never reaches back into it, so an
  /// offline map failing to load cannot stall a map settings read.
  void setOfflineMaps(List<OfflineMap> maps) {
    _offlineMaps = List.unmodifiable(maps);

    // A pin pointing at a deleted map would silently mean "no map"; clearing
    // it puts the user back on automatic selection instead.
    if (_offlineMapId != null && !maps.any((map) => map.id == _offlineMapId)) {
      _offlineMapId = null;
      unawaited(_write(offlineMapKey, ''));
    }

    notifyListeners();
  }

  /// Tells the resolver where the map is, for coverage checks.
  ///
  /// Presentation only, and deliberately one-way: this service never asks for
  /// a location, so nothing here can touch the GPS pipeline.
  void setLocation(LatLng? location) {
    if (_location == location) return;
    _location = location;
    notifyListeners();
  }

  /// Tells the resolver how far in the map is zoomed.
  ///
  /// Presentation only, and one-way, exactly like [setLocation]. Ignored when
  /// the rounded value has not changed, so a pinch does not re-resolve the
  /// basemap sixty times a second.
  void setZoom(double? zoom) {
    final rounded = zoom?.round();
    if (_zoom == rounded) return;
    _zoom = rounded;
    notifyListeners();
  }

  Future<void> setKind(MapProviderKind kind) async {
    if (_kind == kind) return;
    _kind = kind;
    notifyListeners();
    await _write(providerKey, kind.name);
  }

  /// Records that the one-time provider offer has been made.
  ///
  /// Written the moment the prompt is shown rather than when it is answered:
  /// a prompt the user swiped away, or was interrupted mid-way through, has
  /// still been seen, and showing it again would be the annoyance.
  Future<void> markProviderIntroSeen() async {
    if (_introSeen) return;
    _introSeen = true;
    notifyListeners();
    await _write(introSeenKey, 'true');
  }

  Future<void> setStyle(MapStyle style) async {
    if (_style == style) return;
    _style = style;
    notifyListeners();
    await _write(styleKey, style.name);
  }

  /// Null follows the active map style. Custom marker colours are opaque.
  Future<void> setVehicleMarkerColor(Color? color) async {
    final opaque = color == null
        ? null
        : Color(0xff000000 | (color.toARGB32() & 0xffffff));
    if (_vehicleMarkerColor == opaque) return;
    _vehicleMarkerColor = opaque;
    notifyListeners();
    await _write(
      vehicleMarkerColorKey,
      opaque == null
          ? ''
          : (opaque.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0'),
    );
  }

  /// Stores a MapTiler key, or clears it when [key] is blank.
  Future<void> setMapTilerKey(String key) async {
    _maptilerKey = key.trim();
    notifyListeners();
    await _write(maptilerKeyKey, _maptilerKey);
  }

  Future<void> setCustom(CustomProviderSettings settings) async {
    _custom = settings;
    notifyListeners();

    await _write(customUrlKey, settings.tileUrl.trim());
    await _write(customKeyKey, settings.apiKey.trim());
    await _write(customNameKey, settings.name.trim());
    await _write(customAttributionKey, settings.attribution.trim());
  }

  /// Restores defaults. Used by tests; harmless in production.
  @visibleForTesting
  void resetCache() {
    _kind = MapProviderKind.openStreetMap;
    _style = MapStyle.standard;
    _maptilerKey = '';
    _custom = const CustomProviderSettings();
    _vehicleMarkerColor = null;
    _introSeen = false;
    _sourceMode = MapSourceMode.automatic;
    _offlineMapId = null;
    _offlineMaps = const [];
    _location = null;
    _zoom = null;
    _loaded = false;
  }

  Future<String?> _read(String key) => _store.read(key);

  Future<void> _write(String key, String value) => _store.write(key, value);
}

/// The store interface, under its original name.
///
/// Kept as an alias rather than renamed at every call site: it is the same
/// interface, now shared with the other settings services.
typedef MapSettingsStore = SettingsStore;
