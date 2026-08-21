import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:car_tracker/core/offline/vector/map_style_sheet.dart';

/// Where map tiles come from.
///
/// Everything downstream reads [MapProviderConfig] rather than asking which
/// provider produced it, which is what let offline join the list without any
/// map widget changing.
enum MapProviderKind {
  /// OpenStreetMap's standard raster tiles. The default, and the reason the
  /// app draws a map on a fresh install with nothing configured: no account,
  /// no key, no sign-up.
  ///
  /// Their tile usage policy asks for an identifying User-Agent, which
  /// `AppTileLayer` supplies, and discourages bulk downloading — which is
  /// exactly what an offline provider would do, so offline will not be built
  /// on this one.
  openStreetMap,

  /// MapTiler's raster XYZ tiles. Optional, needs a key, and in exchange
  /// offers the style catalogue below.
  maptiler,

  /// Any XYZ raster server the user points the app at.
  custom,

  /// An archive on this device. Needs no network at all.
  offline;

  String get label => switch (this) {
    MapProviderKind.openStreetMap => 'OpenStreetMap',
    MapProviderKind.maptiler => 'MapTiler',
    MapProviderKind.custom => 'Custom',
    MapProviderKind.offline => 'Offline map',
  };

  /// One line explaining the trade-off, for the provider picker.
  String get description => switch (this) {
    MapProviderKind.openStreetMap =>
      'Works out of the box. No account or API key.',
    MapProviderKind.maptiler =>
      'Extra map styles, including satellite. Needs a free API key.',
    MapProviderKind.custom => 'Any XYZ tile server you host or subscribe to.',
    MapProviderKind.offline =>
      'A map stored on this device. Works with no connection.',
  };

  bool get requiresApiKey => this == MapProviderKind.maptiler;

  /// The styles this provider can actually draw.
  ///
  /// The single source of truth for the Settings picker: a provider that
  /// serves one look reports one style, and the UI hides the row rather than
  /// offering a choice that is not a choice. Adding a MapTiler style means
  /// adding a [MapStyle] value here — no widget changes.
  List<MapStyle> get supportedStyles => switch (this) {
    // These serve exactly one look. OSM's is OSM's; a custom server's is
    // whatever that server draws; an archive's is whatever was baked into it.
    MapProviderKind.openStreetMap => const [MapStyle.standard],
    MapProviderKind.custom => const [MapStyle.standard],
    MapProviderKind.offline => const [MapStyle.standard],
    MapProviderKind.maptiler => const [
      MapStyle.standard,
      MapStyle.dark,
      MapStyle.basic,
      MapStyle.basicDark,
      MapStyle.outdoor,
      MapStyle.topographic,
      MapStyle.satellite,
      MapStyle.hybrid,
    ],
  };

  MapStyle get defaultStyle => supportedStyles.first;

  bool supports(MapStyle style) => supportedStyles.contains(style);

  static MapProviderKind fromName(String? name) =>
      MapProviderKind.values.firstWhere(
        (kind) => kind.name == name,
        // A fresh install has nothing stored, and lands on the provider that
        // needs no configuration.
        orElse: () => MapProviderKind.openStreetMap,
      );
}

/// What the map's own pixels look like underneath the app's controls.
///
/// Deliberately not the app's theme. A light app can be showing a dark map,
/// and a dark app can be showing satellite imagery; controls have to be
/// readable in all four combinations, and the theme alone cannot tell them
/// which case they are in.
enum MapSurface {
  /// Pale cartography. Dark control content reads well over it.
  light,

  /// Dark cartography. Light control content reads well over it.
  dark,

  /// Aerial photography: bright sky, black water, and everything between,
  /// often within one screen. Neither light nor dark content is safe on its
  /// own, so controls covering imagery need a real backing.
  imagery,
}

/// The image format a tile endpoint serves.
enum MapTileFormat {
  png,
  jpg;

  String get extension => name;
}

/// The map looks the app offers.
///
/// Every [maptilerId] here is a current, non-deprecated map id taken from
/// MapTiler's own published style catalogue — not a guess from a product name.
/// The app previously shipped `streets-v2`, which MapTiler now marks
/// deprecated in favour of `streets-v4`; the whole set has moved to the v4
/// generation for that reason.
///
/// Not every provider draws every style. [MapProviderKind.supportedStyles]
/// decides which of these a given provider offers, and [MapProviders.resolve]
/// falls back rather than requesting a style a provider does not have.
enum MapStyle {
  /// The provider's own everyday map. Also the sole style for providers that
  /// serve one look, which is why it is first.
  standard(
    label: 'Standard',
    description: 'Detailed roads, labels and places.',
    maptilerId: 'streets-v4',
  ),

  dark(
    label: 'Streets Dark',
    description: 'The same detail on a low-light palette, for night driving.',
    maptilerId: 'streets-v4-dark',
    surface: MapSurface.dark,
  ),

  basic(
    label: 'Basic',
    description:
        'Fewer labels, so a recorded route stays the loudest thing '
        'on screen.',
    maptilerId: 'base-v4',
  ),

  basicDark(
    label: 'Basic Dark',
    description: 'The simplified map on a dark background.',
    maptilerId: 'base-v4-dark',
    surface: MapSurface.dark,
  ),

  outdoor(
    label: 'Outdoor',
    description: 'Terrain, trails and land cover. Useful off the main roads.',
    maptilerId: 'outdoor-v4',
  ),

  topographic(
    label: 'Topographic',
    description: 'Contours and hillshading, for elevation on a drive.',
    maptilerId: 'topo-v4',
  ),

  satellite(
    label: 'Satellite',
    description: 'Aerial imagery with no labels.',
    maptilerId: 'satellite-v4',
    // Imagery, so the endpoint is asked for JPEG rather than PNG.
    format: MapTileFormat.jpg,
    surface: MapSurface.imagery,
  ),

  hybrid(
    label: 'Hybrid',
    description: 'Aerial imagery with road names over it.',
    maptilerId: 'hybrid-v4',
    format: MapTileFormat.jpg,
    surface: MapSurface.imagery,
  );

  const MapStyle({
    required this.label,
    required this.description,
    required this.maptilerId,
    this.format = MapTileFormat.png,
    this.surface = MapSurface.light,
  });

  final String label;

  /// A sentence for the picker. Says what the style is for, not what it is
  /// called a second time.
  final String description;

  /// The map id in MapTiler's raster tile path.
  final String maptilerId;

  final MapTileFormat format;

  /// What this style paints underneath the app's map controls.
  final MapSurface surface;

  static MapStyle fromName(String? name) => MapStyle.values.firstWhere(
    (style) => style.name == name,
    orElse: () => MapStyle.standard,
  );
}

/// Why a provider cannot currently be drawn.
enum MapProviderProblem {
  /// MapTiler is selected but no key was compiled in or entered.
  missingApiKey,

  /// Offline is selected but no usable map is registered.
  noOfflineMap,

  /// An offline map is selected but does not reach here.
  outsideOfflineCoverage,

  /// The archive is registered but will not open.
  offlineMapUnreadable,

  /// A vector archive with no style that can draw it.
  offlineMapNeedsStyle,

  /// A custom provider is selected but has no usable tile URL.
  missingTileUrl,

  /// The custom URL is not a tile template this app can use.
  invalidTileUrl;

  String get message => switch (this) {
    MapProviderProblem.missingApiKey =>
      'MapTiler needs an API key before it can draw tiles. '
          'OpenStreetMap works without one.',
    MapProviderProblem.missingTileUrl =>
      'This custom provider has no tile URL yet.',
    MapProviderProblem.invalidTileUrl =>
      'That tile URL is not a valid XYZ template.',
    MapProviderProblem.noOfflineMap =>
      'No offline map has been added yet. Import one in Settings › Maps.',
    MapProviderProblem.outsideOfflineCoverage =>
      'This offline map doesn’t cover this area.',
    MapProviderProblem.offlineMapUnreadable =>
      'This offline map could not be opened.',
    MapProviderProblem.offlineMapNeedsStyle =>
      'This vector map needs a style before it can be drawn. Choose one in '
          'Settings › Maps › Offline Maps.',
  };
}

/// Where the app should look for tiles.
///
/// Separate from [MapProviderKind] because they answer different questions.
/// The kind is *which* source; this is *when* to use it. Someone can prefer
/// MapTiler and still want it to fall back to an archive in a tunnel, and
/// forcing that into one list would make "MapTiler" and "MapTiler, or offline
/// if the signal drops" two unrelated entries.
enum MapSourceMode {
  /// Online while there is a connection, offline when there is not.
  automatic,

  /// Only the chosen online provider. A blank map when offline.
  online,

  /// Only an archive on this device. Never touches the network.
  offline;

  String get label => switch (this) {
    MapSourceMode.automatic => 'Automatic',
    MapSourceMode.online => 'Online only',
    MapSourceMode.offline => 'Offline only',
  };

  String get description => switch (this) {
    MapSourceMode.automatic =>
      'Read an offline map wherever one covers you, and use the online '
          'provider everywhere else.',
    MapSourceMode.online => 'Only fetch tiles from the online provider.',
    MapSourceMode.offline =>
      'Only use maps stored on this device. Never uses data.',
  };

  static MapSourceMode fromName(String? name) =>
      MapSourceMode.values.firstWhere(
        (mode) => mode.name == name,
        // Automatic is the behaviour people expect from a maps app, and it is
        // the only mode that is never wrong: online when it can be, offline
        // when it must be.
        orElse: () => MapSourceMode.automatic,
      );
}

/// The offline archive a resolution should draw, described without opening it.
///
/// Carries the style for a vector archive, because "which archive" and "how
/// it should look" are one decision from the map widget's point of view and
/// two from the service's.
///
/// Keeps [MapProviders.resolve] pure: the service decides *which* map applies
/// at the current location, and hands the answer down as data. The provider
/// layer never reaches into storage.
class OfflineMapDescriptor {
  const OfflineMapDescriptor({
    required this.id,
    required this.name,
    this.content = TileContent.raster,
    this.style,
    this.minZoom = 1,
    this.maxZoom = 19,
    this.attribution = '',
  });

  final int id;
  final String name;
  final double minZoom;
  final double maxZoom;

  /// Pictures or geometry.
  final TileContent content;

  /// The style a vector archive is drawn with. Always null for raster, and
  /// never null for a vector archive that reached this far — an archive with
  /// no compatible style is not usable and never becomes a descriptor.
  final MapStyleSheet? style;

  /// Whatever the archive's own licence requires, where it declares one.
  final String attribution;
}

/// What the user has configured for a custom provider.
class CustomProviderSettings {
  const CustomProviderSettings({
    this.tileUrl = '',
    this.apiKey = '',
    this.name = '',
    this.attribution = '',
  });

  /// An XYZ template, e.g. `https://tiles.example.com/{z}/{x}/{y}.png`.
  final String tileUrl;

  /// Optional. Plenty of tile servers need no key at all, so an empty key is
  /// a valid configuration rather than an incomplete one.
  final String apiKey;

  final String name;
  final String attribution;

  bool get isConfigured => tileUrl.trim().isNotEmpty;

  CustomProviderSettings copyWith({
    String? tileUrl,
    String? apiKey,
    String? name,
    String? attribution,
  }) {
    return CustomProviderSettings(
      tileUrl: tileUrl ?? this.tileUrl,
      apiKey: apiKey ?? this.apiKey,
      name: name ?? this.name,
      attribution: attribution ?? this.attribution,
    );
  }

  /// Redacts the key. This object ends up in debug output and error text, and
  /// a key that leaks into a log is a key that has to be rotated.
  @override
  String toString() =>
      'CustomProviderSettings(tileUrl: $tileUrl, name: $name, '
      'apiKey: ${apiKey.isEmpty ? 'none' : 'set'})';
}

/// A tile source, resolved and ready for a `TileLayer`.
///
/// The only thing map widgets ever see. They do not know whether the tiles are
/// OpenStreetMap's, MapTiler's, someone's own server, or one day a file on
/// disk, and they never hold a key.
class MapProviderConfig {
  const MapProviderConfig({
    required this.kind,
    required this.name,
    required this.tileUrl,
    required this.attribution,
    this.style = MapStyle.standard,
    this.problem,
    this.minZoom = 1,
    this.maxZoom = 19,
    this.offlineMapId,
    this.content = TileContent.raster,
    this.styleSheet,
  });

  /// A config that cannot draw anything, carrying the reason why.
  const MapProviderConfig.unusable({
    required this.kind,
    required this.name,
    required MapProviderProblem this.problem,
    this.style = MapStyle.standard,
  }) : tileUrl = '',
       attribution = '',
       minZoom = 1,
       maxZoom = 19,
       offlineMapId = null,
       content = TileContent.raster,
       styleSheet = null;

  final MapProviderKind kind;

  /// What to call this source in the UI.
  final String name;

  /// The fully resolved template, key already substituted.
  final String tileUrl;

  final String attribution;

  /// The style actually in effect, which is not necessarily the stored one:
  /// see [MapProviders.effectiveStyle].
  final MapStyle style;

  /// Null when the provider is ready to draw.
  final MapProviderProblem? problem;

  final double minZoom;
  final double maxZoom;

  /// The archive to read, when [kind] is offline.
  final int? offlineMapId;

  /// Whether the tiles are pictures or geometry.
  ///
  /// The one thing that decides which renderer draws this config. Online
  /// providers are always raster: every provider the app offers serves
  /// images.
  final TileContent content;

  /// The style sheet a vector archive is drawn with.
  ///
  /// Distinct from [style], which names one of the app's raster looks. A
  /// vector archive's appearance is a whole document, not a menu choice.
  final MapStyleSheet? styleSheet;

  /// Whether this config draws from a file rather than the network.
  bool get isOffline => kind == MapProviderKind.offline;

  /// Whether drawing this needs the vector renderer rather than a tile layer.
  bool get isVector => content == TileContent.vector;

  /// What the tiles look like under the app's controls.
  ///
  /// A custom server is reported as [MapSurface.imagery] — not because it
  /// draws photographs, but because the app has no idea what it draws, and
  /// imagery is the treatment that stays readable over anything. A provider
  /// that cannot draw at all leaves the theme in charge, since the "map"
  /// underneath the controls is the app's own background.
  /// Null when nothing is being drawn: there is no map surface to adapt to,
  /// so the caller should fall back to the app's own theme.
  MapSurface? get surface {
    if (!isUsable) return null;

    // A vector archive is the one offline case where the app knows exactly
    // what is being drawn, because it chose the colours: the style says
    // whether the map is light or dark, and the controls can follow it
    // properly instead of hedging.
    final sheet = styleSheet;
    if (sheet != null) return sheet.surface;

    // Same reasoning as a custom server: an imported raster archive can be a
    // street map, a topographic sheet or an aerial mosaic, and the app has no
    // way to know which. Imagery is the treatment readable over all three.
    if (kind == MapProviderKind.custom || isOffline) return MapSurface.imagery;
    return style.surface;
  }

  /// The styles the picker should offer for this provider.
  ///
  /// Read by Settings so no widget has to know which provider has a catalogue
  /// and which serves one look.
  List<MapStyle> get supportedStyles => kind.supportedStyles;

  /// Whether offering a style choice at all would mean anything here.
  bool get hasStyleChoice => supportedStyles.length > 1;

  /// An offline config has no URL and is usable anyway — that is the point.
  bool get isUsable =>
      problem == null &&
      (isOffline ? offlineMapId != null : tileUrl.isNotEmpty);

  /// Never prints [tileUrl]: for MapTiler it carries the API key as a query
  /// parameter, and this object is exactly the sort of thing that gets dumped
  /// into a log while debugging.
  @override
  String toString() =>
      'MapProviderConfig(${kind.name}, $name, '
      '${isUsable ? 'ready' : problem!.name})';
}

/// Builds tile configurations from settings.
///
/// Pure and synchronous: given what the user chose and what key is available,
/// there is exactly one right answer, and it is worth being able to test every
/// branch of it without a database or a network.
abstract final class MapProviders {
  /// The MapTiler key compiled into the build.
  ///
  /// Supplied at build time rather than committed:
  /// `flutter run --dart-define=MAPTILER_API_KEY=...`. Absent by default,
  /// which is not a failure any more — the default provider needs no key.
  static const String buildTimeMapTilerKey = String.fromEnvironment(
    'MAPTILER_API_KEY',
  );

  static const String maptilerAttribution = '© MapTiler © OpenStreetMap';

  static const String osmAttribution = '© OpenStreetMap contributors';

  /// OpenStreetMap's standard tile endpoint.
  static const String osmTemplate =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  /// The XYZ placeholders a custom template has to carry.
  static const List<String> requiredPlaceholders = ['{z}', '{x}', '{y}'];

  /// Whether [url] is a tile template this app can actually request.
  ///
  /// Deliberately strict about the scheme: a template the map cannot fetch is
  /// worse than no template, because it fails one tile at a time on a screen
  /// the user is looking at rather than at the moment they typed it.
  static bool isValidTileUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return false;

    for (final placeholder in requiredPlaceholders) {
      if (!trimmed.contains(placeholder)) return false;
    }

    // Uri.parse tolerates almost anything, so the scheme and host are checked
    // explicitly. The braces are stripped first because they are not legal URI
    // characters and would otherwise fail an otherwise perfect template.
    final parsed = Uri.tryParse(
      trimmed.replaceAll('{', '').replaceAll('}', ''),
    );
    if (parsed == null) return false;
    if (parsed.host.isEmpty) return false;

    return parsed.scheme == 'https' || parsed.scheme == 'http';
  }

  /// Why [url] is not acceptable, or null when it is.
  static MapProviderProblem? tileUrlProblem(String url) {
    if (url.trim().isEmpty) return MapProviderProblem.missingTileUrl;
    if (!isValidTileUrl(url)) return MapProviderProblem.invalidTileUrl;
    return null;
  }

  /// The style [kind] will actually draw, given a stored preference.
  ///
  /// A stored style outlives the provider it was chosen for: pick Satellite,
  /// switch to OpenStreetMap, and the preference is still Satellite. Rather
  /// than clear it — which would lose the choice on the way back — the
  /// unsupported style is ignored here and the stored value left alone.
  static MapStyle effectiveStyle(MapProviderKind kind, MapStyle style) =>
      kind.supports(style) ? style : kind.defaultStyle;

  /// MapTiler's raster XYZ endpoint for [style].
  static String maptilerTemplate(MapStyle style) =>
      'https://api.maptiler.com/maps/${style.maptilerId}'
      '/{z}/{x}/{y}.${style.format.extension}';

  /// Resolves the configuration the map should draw.
  ///
  /// [maptilerKey] overrides the compiled-in key, which is what lets a key
  /// entered in Settings take effect without a rebuild.
  static MapProviderConfig resolve({
    required MapProviderKind kind,
    MapStyle style = MapStyle.standard,
    CustomProviderSettings custom = const CustomProviderSettings(),
    String? maptilerKey,
    OfflineMapDescriptor? offlineMap,
    MapProviderProblem? offlineProblem,
  }) {
    final effective = effectiveStyle(kind, style);

    switch (kind) {
      case MapProviderKind.offline:
        if (offlineMap == null) {
          return MapProviderConfig.unusable(
            kind: MapProviderKind.offline,
            name: 'Offline map',
            // The caller knows which of the offline failures happened —
            // nothing imported, nothing covering here, or nothing readable —
            // and that distinction is the whole value of the message.
            problem: offlineProblem ?? MapProviderProblem.noOfflineMap,
          );
        }

        return MapProviderConfig(
          kind: MapProviderKind.offline,
          name: offlineMap.name,
          content: offlineMap.content,
          styleSheet: offlineMap.style,
          // Deliberately empty: an offline config is drawn from a tile source,
          // not fetched from a URL, and a URL here would be a lie that some
          // future caller would try to open.
          tileUrl: '',
          attribution: offlineMap.attribution,
          offlineMapId: offlineMap.id,
          minZoom: offlineMap.minZoom,
          maxZoom: offlineMap.maxZoom,
        );

      case MapProviderKind.openStreetMap:
        return const MapProviderConfig(
          kind: MapProviderKind.openStreetMap,
          name: 'OpenStreetMap',
          tileUrl: osmTemplate,
          attribution: osmAttribution,
          maxZoom: 19,
        );

      case MapProviderKind.maptiler:
        final key = (maptilerKey ?? '').trim().isNotEmpty
            ? maptilerKey!.trim()
            : buildTimeMapTilerKey.trim();

        if (key.isEmpty) {
          return MapProviderConfig.unusable(
            kind: MapProviderKind.maptiler,
            name: 'MapTiler',
            problem: MapProviderProblem.missingApiKey,
            style: effective,
          );
        }

        return MapProviderConfig(
          kind: MapProviderKind.maptiler,
          name: 'MapTiler ${effective.label}',
          tileUrl: '${maptilerTemplate(effective)}?key=$key',
          attribution: maptilerAttribution,
          style: effective,
          maxZoom: 20,
        );

      case MapProviderKind.custom:
        final problem = tileUrlProblem(custom.tileUrl);
        final name = custom.name.trim().isEmpty
            ? 'Custom provider'
            : custom.name.trim();

        if (problem != null) {
          return MapProviderConfig.unusable(
            kind: MapProviderKind.custom,
            name: name,
            problem: problem,
          );
        }

        return MapProviderConfig(
          kind: MapProviderKind.custom,
          name: name,
          tileUrl: _applyCustomKey(custom.tileUrl.trim(), custom.apiKey.trim()),
          attribution: custom.attribution.trim(),
        );
    }
  }

  /// Appends the key only when the user gave one.
  ///
  /// A `{key}` placeholder is honoured where the server wants it in the path;
  /// otherwise the key goes on as a query parameter. Servers that need no key
  /// get an untouched URL rather than a stray empty parameter.
  static String _applyCustomKey(String url, String key) {
    if (key.isEmpty) return url;
    if (url.contains('{key}')) return url.replaceAll('{key}', key);

    return url.contains('?') ? '$url&key=$key' : '$url?key=$key';
  }
}
