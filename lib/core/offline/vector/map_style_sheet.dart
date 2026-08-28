import 'dart:convert';

import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/core/offline/vector/bundled_styles.dart';
import 'package:car_tracker/core/offline/vector/vector_schema.dart';
import 'package:flutter/foundation.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as vtr;

/// Why a style cannot be used with a given archive.
enum StyleProblem {
  /// Not a Mapbox/MapLibre style document at all.
  notAStyle,

  /// A style document with a version this app does not read.
  unsupportedVersion,

  /// A valid style whose layers name a schema the archive does not use.
  ///
  /// The failure mode this exists to prevent: an OpenMapTiles style over a
  /// Protomaps archive draws a blank rectangle, with no error anywhere,
  /// because every `source-layer` it asks for is simply absent.
  wrongSchema,

  /// A style that references remote sprites or glyphs, which an offline map
  /// cannot fetch.
  needsNetwork;

  String get message => switch (this) {
    StyleProblem.notAStyle =>
      'That file isn’t a Mapbox or MapLibre style document.',
    StyleProblem.unsupportedVersion =>
      'That style uses a version this app cannot read. Version 8 styles work.',
    StyleProblem.wrongSchema =>
      'That style is written for a different set of map layers than this '
          'archive contains, so it would draw an empty map.',
    StyleProblem.needsNetwork =>
      'That style loads sprites or fonts from the internet, which an offline '
          'map cannot do.',
  };
}

/// A style sheet, and what it is for.
///
/// A vector archive holds geometry and nothing else. Which of its features
/// are roads, what colour water is, and whether anything is labelled all come
/// from here. There is no sensible default: a style is as necessary to a
/// vector map as the tiles are.
@immutable
class MapStyleSheet {
  const MapStyleSheet({
    required this.id,
    required this.label,
    required this.schema,
    required this.surface,
    required this.json,
    this.isBundled = true,
  });

  /// Stable identifier, stored against the map.
  final String id;

  /// What the picker calls it.
  final String label;

  /// The tile schema this style is written against.
  final VectorSchema schema;

  /// What the drawn map looks like, so the app's controls can stay legible
  /// over it. The same [MapSurface] a raster style reports — the contrast
  /// system never learns that a vector renderer exists.
  final MapSurface surface;

  final Map<String, Object?> json;

  final bool isBundled;

  /// This style as the renderer's own theme.
  ///
  /// Parses the document, so callers should hold the result rather than
  /// calling it per frame.
  vtr.Theme buildTheme() => vtr.ThemeReader().read(json);

  /// The source ids this style expects to be fed.
  Set<String> get sources {
    final layers = json['layers'];
    if (layers is! List) return const {};

    return {
      for (final layer in layers)
        if (layer is Map && layer['source'] is String)
          layer['source'] as String,
    };
  }

  /// The `source-layer` names this style draws.
  Set<String> get sourceLayers {
    final layers = json['layers'];
    if (layers is! List) return const {};

    return {
      for (final layer in layers)
        if (layer is Map && layer['source-layer'] is String)
          (layer['source-layer'] as String).toLowerCase(),
    };
  }

  /// Whether this style can draw an archive using [archiveSchema].
  ///
  /// A style with no declared schema is allowed against anything: it is
  /// usually a hand-written style for one particular archive, and refusing it
  /// would leave a custom build with no way to be drawn at all.
  StyleProblem? problemFor(
    VectorSchema archiveSchema,
    Set<String> archiveLayers,
  ) {
    if (!schema.isKnown || !archiveSchema.isKnown) {
      // Nothing to compare schemas with, so fall back to the direct question:
      // does this style name any layer the archive actually has?
      if (archiveLayers.isEmpty) return null;
      final shared = sourceLayers.intersection(archiveLayers);
      return shared.isEmpty ? StyleProblem.wrongSchema : null;
    }

    return schema == archiveSchema ? null : StyleProblem.wrongSchema;
  }

  /// [fromJson], with the last few results kept.
  ///
  /// Parsing is not free — a real style document is tens of kilobytes of
  /// JSON — and the resolved style is read from `MapSettingsService.config`,
  /// which every map widget consults while building a frame. Uncached, a
  /// custom style was decoded several times per frame for as long as it was
  /// the active map.
  ///
  /// Keyed on the document itself, so editing a style is picked up while
  /// re-reading the same one is free. Bounded because the key is a whole
  /// style document: a handful of archives with custom styles is the realistic
  /// case, and an unbounded map of those would be megabytes held forever.
  static (MapStyleSheet?, StyleProblem?) parseCached(
    String source, {
    required String id,
    String? label,
  }) {
    final key = '$id\u0000$source';

    final hit = _parseCache[key];
    if (hit != null) return hit;

    final result = fromJson(source, id: id, label: label);

    if (_parseCache.length >= _parseCacheLimit) {
      _parseCache.remove(_parseCache.keys.first);
    }
    _parseCache[key] = result;

    return result;
  }

  /// Insertion-ordered, so the oldest entry is the one evicted.
  static final Map<String, (MapStyleSheet?, StyleProblem?)> _parseCache = {};
  static const int _parseCacheLimit = 8;

  /// Empties the parse cache. Tests only — nothing in the app needs it,
  /// because the cache key is the document.
  @visibleForTesting
  static void clearParseCache() => _parseCache.clear();

  /// Reads a user-supplied `style.json`.
  ///
  /// Returns the sheet, or the reason it cannot be used. Validated rather
  /// than trusted: a style that references remote glyphs would work on the
  /// desk of whoever wrote it and fail silently in a tunnel.
  static (MapStyleSheet?, StyleProblem?) fromJson(
    String source, {
    required String id,
    String? label,
  }) {
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return (null, StyleProblem.notAStyle);
    }

    if (decoded is! Map<String, Object?>) return (null, StyleProblem.notAStyle);

    final version = decoded['version'];
    if (decoded['layers'] is! List) return (null, StyleProblem.notAStyle);
    if (version is! int) return (null, StyleProblem.notAStyle);
    if (version != 8) return (null, StyleProblem.unsupportedVersion);

    // Sprites and glyphs are the two things a style needs that the archive
    // cannot supply. Sources are not checked: whatever URL they name, the
    // vector layer feeds every source in the style from the local archive,
    // so a remote source id is inert rather than a dependency.
    //
    // `sprite` is a string in a v8 style and a list of `{id, url}` in the
    // MapLibre extension, and either form can be protocol-relative.
    for (final key in ['sprite', 'glyphs']) {
      if (_isRemote(decoded[key])) return (null, StyleProblem.needsNetwork);
    }

    final sheet = MapStyleSheet(
      id: id,
      label: label ?? (decoded['name'] as String?) ?? 'Custom style',
      schema: VectorSchema.identify(_layerNamesOf(decoded)),
      surface: _surfaceOf(decoded),
      json: decoded,
      isBundled: false,
    );

    return (sheet, null);
  }

  /// Whether a style property points off the device.
  ///
  /// `http:`, `https:` and the protocol-relative `//host/...`. A relative
  /// path or a `file:`/`asset:` reference is local and allowed through.
  static bool _isRemote(Object? value) {
    if (value is String) {
      final trimmed = value.trim().toLowerCase();
      return trimmed.startsWith('http://') ||
          trimmed.startsWith('https://') ||
          trimmed.startsWith('//');
    }

    if (value is List) return value.any(_isRemote);

    // The `{id, url}` form. Only the url matters; the id is a name.
    if (value is Map) return _isRemote(value['url']);

    return false;
  }

  static Iterable<String> _layerNamesOf(Map<String, Object?> style) {
    final layers = style['layers'];
    if (layers is! List) return const [];

    return [
      for (final layer in layers)
        if (layer is Map && layer['source-layer'] is String)
          layer['source-layer'] as String,
    ];
  }

  /// Guesses light or dark from the style's own background colour.
  ///
  /// Only used for a user-supplied style, where nobody has told us. The app's
  /// controls have to sit on top of whatever this draws, and getting it wrong
  /// means white text on a white map.
  static MapSurface _surfaceOf(Map<String, Object?> style) {
    final layers = style['layers'];
    if (layers is! List) return MapSurface.light;

    for (final layer in layers) {
      if (layer is! Map) continue;
      if (layer['type'] != 'background') continue;

      final paint = layer['paint'];
      if (paint is! Map) continue;

      final colour = paint['background-color'];
      if (colour is! String) continue;

      final luminance = _luminanceOf(colour);
      if (luminance != null) {
        return luminance < 0.4 ? MapSurface.dark : MapSurface.light;
      }
    }

    return MapSurface.light;
  }

  /// Rough perceived brightness of `#rrggbb`, 0 to 1. Null if unparseable.
  static double? _luminanceOf(String colour) {
    final hex = colour.replaceFirst('#', '');
    if (hex.length != 6) return null;

    final value = int.tryParse(hex, radix: 16);
    if (value == null) return null;

    final r = (value >> 16) & 0xFF;
    final g = (value >> 8) & 0xFF;
    final b = value & 0xFF;

    return (0.299 * r + 0.587 * g + 0.114 * b) / 255;
  }
}

/// The style sheets available to a vector archive.
abstract final class BundledStyles {
  static final MapStyleSheet protomapsLight = MapStyleSheet(
    id: 'protomaps-light',
    label: 'Light',
    schema: VectorSchema.protomaps,
    surface: MapSurface.light,
    json: BundledStyleData.protomaps(dark: false),
  );

  static final MapStyleSheet protomapsDark = MapStyleSheet(
    id: 'protomaps-dark',
    label: 'Dark',
    schema: VectorSchema.protomaps,
    surface: MapSurface.dark,
    json: BundledStyleData.protomaps(dark: true),
  );

  static final MapStyleSheet openMapTilesLight = MapStyleSheet(
    id: 'openmaptiles-light',
    label: 'Light',
    schema: VectorSchema.openMapTiles,
    surface: MapSurface.light,
    json: BundledStyleData.openMapTiles(dark: false),
  );

  static final MapStyleSheet openMapTilesDark = MapStyleSheet(
    id: 'openmaptiles-dark',
    label: 'Dark',
    schema: VectorSchema.openMapTiles,
    surface: MapSurface.dark,
    json: BundledStyleData.openMapTiles(dark: true),
  );

  static final MapStyleSheet shortbreadLight = MapStyleSheet(
    id: 'shortbread-light',
    label: 'Light',
    schema: VectorSchema.shortbread,
    surface: MapSurface.light,
    json: BundledStyleData.shortbread(dark: false),
  );

  static final MapStyleSheet shortbreadDark = MapStyleSheet(
    id: 'shortbread-dark',
    label: 'Dark',
    schema: VectorSchema.shortbread,
    surface: MapSurface.dark,
    json: BundledStyleData.shortbread(dark: true),
  );

  static List<MapStyleSheet> get all => [
    protomapsLight,
    protomapsDark,
    openMapTilesLight,
    openMapTilesDark,
    shortbreadLight,
    shortbreadDark,
  ];

  /// The styles that can draw an archive using [schema].
  ///
  /// Empty for an unrecognised schema, which is the honest answer: no bundled
  /// style knows what that archive's layers are called, and offering one
  /// anyway would draw an empty map with no explanation.
  static List<MapStyleSheet> forSchema(VectorSchema schema) =>
      all.where((style) => style.schema == schema).toList();

  /// The style to use when the user has not chosen one.
  static MapStyleSheet? defaultFor(VectorSchema schema) =>
      forSchema(schema).firstOrNull;

  static MapStyleSheet? byId(String? id) {
    if (id == null) return null;
    return all.where((style) => style.id == id).firstOrNull;
  }
}
