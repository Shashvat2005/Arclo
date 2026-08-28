import 'package:car_tracker/core/offline/vector/vector_schema.dart';

/// The style sheets that ship with the app.
///
/// Written as Dart literals rather than bundled JSON assets so they can be
/// read in a unit test without a Flutter asset bundle, and so a typo is a
/// compile error rather than a blank map.
///
/// Deliberately modest cartography: land, water, landuse, roads by class,
/// buildings, boundaries and place labels. Enough to drive by, and small
/// enough to read. A user who wants Google's cartography can import their own
/// style — see [MapStyleSheet.fromJson].
abstract final class BundledStyleData {
  /// Colours shared by both schemas, so light Protomaps and light
  /// OpenMapTiles are recognisably the same map.
  static const _lightLand = '#f8f4f0';
  static const _lightWater = '#a8c8e8';
  static const _lightGreen = '#d4e4c8';
  static const _lightBuilding = '#e4ded7';
  static const _lightRoadFill = '#ffffff';
  static const _lightRoadCase = '#d9d0c6';
  static const _lightMajor = '#fbf0d0';
  static const _lightText = '#3c3733';
  static const _lightHalo = '#f8f4f0';
  static const _lightBoundary = '#b0a89f';

  static const _darkLand = '#12161d';
  static const _darkWater = '#0e2438';
  static const _darkGreen = '#16241a';
  static const _darkBuilding = '#1b212b';
  static const _darkRoadFill = '#2b3340';
  static const _darkRoadCase = '#161b23';
  static const _darkMajor = '#3a4453';
  static const _darkText = '#c9d2de';
  static const _darkHalo = '#0b0e13';
  static const _darkBoundary = '#39424f';

  /// A width that grows with zoom, in the form the renderer understands.
  static Map<String, Object> _width(List<List<Object>> stops) => {
    'base': 1.4,
    'stops': stops,
  };

  // ---------------------------------------------------------------- Protomaps

  static Map<String, Object?> protomaps({required bool dark}) {
    final land = dark ? _darkLand : _lightLand;
    final water = dark ? _darkWater : _lightWater;
    final green = dark ? _darkGreen : _lightGreen;
    final building = dark ? _darkBuilding : _lightBuilding;
    final roadFill = dark ? _darkRoadFill : _lightRoadFill;
    final roadCase = dark ? _darkRoadCase : _lightRoadCase;
    final major = dark ? _darkMajor : _lightMajor;
    final text = dark ? _darkText : _lightText;
    final halo = dark ? _darkHalo : _lightHalo;
    final boundary = dark ? _darkBoundary : _lightBoundary;

    return {
      'version': 8,
      'name': dark ? 'Protomaps Dark' : 'Protomaps Light',
      'sources': {
        'protomaps': {'type': 'vector'},
      },
      'layers': [
        {
          'id': 'background',
          'type': 'background',
          'paint': {'background-color': land},
        },
        {
          'id': 'earth',
          'type': 'fill',
          'source': 'protomaps',
          'source-layer': 'earth',
          'paint': {'fill-color': land},
        },
        {
          'id': 'landuse',
          'type': 'fill',
          'source': 'protomaps',
          'source-layer': 'landuse',
          'paint': {'fill-color': green, 'fill-opacity': 0.7},
        },
        {
          'id': 'natural',
          'type': 'fill',
          'source': 'protomaps',
          'source-layer': 'natural',
          'paint': {'fill-color': green, 'fill-opacity': 0.5},
        },
        {
          'id': 'water',
          'type': 'fill',
          'source': 'protomaps',
          'source-layer': 'water',
          'paint': {'fill-color': water},
        },
        {
          'id': 'buildings',
          'type': 'fill',
          'source': 'protomaps',
          'source-layer': 'buildings',
          'minzoom': 13,
          'paint': {'fill-color': building},
        },
        {
          'id': 'roads-casing',
          'type': 'line',
          'source': 'protomaps',
          'source-layer': 'roads',
          'minzoom': 8,
          'layout': {'line-cap': 'round', 'line-join': 'round'},
          'paint': {
            'line-color': roadCase,
            'line-width': _width([
              [8, 1.0],
              [14, 5.0],
              [18, 22.0],
            ]),
          },
        },
        {
          'id': 'roads-minor',
          'type': 'line',
          'source': 'protomaps',
          'source-layer': 'roads',
          'minzoom': 12,
          'filter': ['!in', 'kind', 'highway', 'major_road'],
          'layout': {'line-cap': 'round', 'line-join': 'round'},
          'paint': {
            'line-color': roadFill,
            'line-width': _width([
              [12, 0.8],
              [16, 4.0],
              [18, 14.0],
            ]),
          },
        },
        {
          'id': 'roads-major',
          'type': 'line',
          'source': 'protomaps',
          'source-layer': 'roads',
          'minzoom': 6,
          'filter': ['in', 'kind', 'highway', 'major_road'],
          'layout': {'line-cap': 'round', 'line-join': 'round'},
          'paint': {
            'line-color': major,
            'line-width': _width([
              [6, 0.8],
              [12, 3.0],
              [16, 9.0],
              [18, 20.0],
            ]),
          },
        },
        {
          'id': 'boundaries',
          'type': 'line',
          'source': 'protomaps',
          'source-layer': 'boundaries',
          'paint': {'line-color': boundary, 'line-width': 1.0},
        },
        {
          'id': 'places',
          'type': 'symbol',
          'source': 'protomaps',
          'source-layer': 'places',
          'minzoom': 4,
          'layout': {'text-field': '{name}', 'text-size': 12.0},
          'paint': {
            'text-color': text,
            'text-halo-color': halo,
            'text-halo-width': 1.2,
          },
        },
      ],
    };
  }

  // ------------------------------------------------------------ OpenMapTiles

  static Map<String, Object?> openMapTiles({required bool dark}) {
    final land = dark ? _darkLand : _lightLand;
    final water = dark ? _darkWater : _lightWater;
    final green = dark ? _darkGreen : _lightGreen;
    final building = dark ? _darkBuilding : _lightBuilding;
    final roadFill = dark ? _darkRoadFill : _lightRoadFill;
    final roadCase = dark ? _darkRoadCase : _lightRoadCase;
    final major = dark ? _darkMajor : _lightMajor;
    final text = dark ? _darkText : _lightText;
    final halo = dark ? _darkHalo : _lightHalo;
    final boundary = dark ? _darkBoundary : _lightBoundary;

    return {
      'version': 8,
      'name': dark ? 'OpenMapTiles Dark' : 'OpenMapTiles Light',
      'sources': {
        'openmaptiles': {'type': 'vector'},
      },
      'layers': [
        {
          'id': 'background',
          'type': 'background',
          'paint': {'background-color': land},
        },
        {
          'id': 'landcover',
          'type': 'fill',
          'source': 'openmaptiles',
          'source-layer': 'landcover',
          'paint': {'fill-color': green, 'fill-opacity': 0.6},
        },
        {
          'id': 'park',
          'type': 'fill',
          'source': 'openmaptiles',
          'source-layer': 'park',
          'paint': {'fill-color': green, 'fill-opacity': 0.5},
        },
        {
          'id': 'water',
          'type': 'fill',
          'source': 'openmaptiles',
          'source-layer': 'water',
          'paint': {'fill-color': water},
        },
        {
          'id': 'waterway',
          'type': 'line',
          'source': 'openmaptiles',
          'source-layer': 'waterway',
          'paint': {'line-color': water, 'line-width': 1.2},
        },
        {
          'id': 'building',
          'type': 'fill',
          'source': 'openmaptiles',
          'source-layer': 'building',
          'minzoom': 13,
          'paint': {'fill-color': building},
        },
        {
          'id': 'transportation-casing',
          'type': 'line',
          'source': 'openmaptiles',
          'source-layer': 'transportation',
          'minzoom': 8,
          'layout': {'line-cap': 'round', 'line-join': 'round'},
          'paint': {
            'line-color': roadCase,
            'line-width': _width([
              [8, 1.0],
              [14, 5.0],
              [18, 22.0],
            ]),
          },
        },
        {
          'id': 'transportation-minor',
          'type': 'line',
          'source': 'openmaptiles',
          'source-layer': 'transportation',
          'minzoom': 12,
          'filter': ['!in', 'class', 'motorway', 'trunk', 'primary'],
          'layout': {'line-cap': 'round', 'line-join': 'round'},
          'paint': {
            'line-color': roadFill,
            'line-width': _width([
              [12, 0.8],
              [16, 4.0],
              [18, 14.0],
            ]),
          },
        },
        {
          'id': 'transportation-major',
          'type': 'line',
          'source': 'openmaptiles',
          'source-layer': 'transportation',
          'minzoom': 5,
          'filter': ['in', 'class', 'motorway', 'trunk', 'primary'],
          'layout': {'line-cap': 'round', 'line-join': 'round'},
          'paint': {
            'line-color': major,
            'line-width': _width([
              [5, 0.8],
              [12, 3.0],
              [16, 9.0],
              [18, 20.0],
            ]),
          },
        },
        {
          'id': 'boundary',
          'type': 'line',
          'source': 'openmaptiles',
          'source-layer': 'boundary',
          'paint': {'line-color': boundary, 'line-width': 1.0},
        },
        {
          'id': 'place',
          'type': 'symbol',
          'source': 'openmaptiles',
          'source-layer': 'place',
          'minzoom': 4,
          'layout': {'text-field': '{name}', 'text-size': 12.0},
          'paint': {
            'text-color': text,
            'text-halo-color': halo,
            'text-halo-width': 1.2,
          },
        },
      ],
    };
  }

  // -------------------------------------------------------------- Shortbread

  /// Shortbread, as produced by tilemaker, Geofabrik and BBBike.
  ///
  /// Written against the schema's real layer and attribute names, taken from
  /// the `vector_layers` metadata of an actual BBBike India extract: `ocean`
  /// and `land` rather than `earth`, `water_polygons` rather than `water`,
  /// `streets` rather than `roads`, and `place_labels` rather than `places`.
  /// Road classes come from `kind`, not `class`.
  static Map<String, Object?> shortbread({required bool dark}) {
    final land = dark ? _darkLand : _lightLand;
    final water = dark ? _darkWater : _lightWater;
    final green = dark ? _darkGreen : _lightGreen;
    final building = dark ? _darkBuilding : _lightBuilding;
    final roadFill = dark ? _darkRoadFill : _lightRoadFill;
    final roadCase = dark ? _darkRoadCase : _lightRoadCase;
    final major = dark ? _darkMajor : _lightMajor;
    final text = dark ? _darkText : _lightText;
    final halo = dark ? _darkHalo : _lightHalo;
    final boundary = dark ? _darkBoundary : _lightBoundary;

    return {
      'version': 8,
      'name': dark ? 'Shortbread Dark' : 'Shortbread Light',
      'sources': {
        'shortbread': {'type': 'vector'},
      },
      'layers': [
        // The background is the sea. Shortbread draws land on top of it,
        // which is the opposite of Protomaps and the reason a Protomaps
        // style over this schema produced a single flat rectangle.
        {
          'id': 'background',
          'type': 'background',
          'paint': {'background-color': water},
        },
        {
          'id': 'ocean',
          'type': 'fill',
          'source': 'shortbread',
          'source-layer': 'ocean',
          'paint': {'fill-color': water},
        },
        {
          'id': 'land',
          'type': 'fill',
          'source': 'shortbread',
          'source-layer': 'land',
          'paint': {'fill-color': land},
        },
        {
          'id': 'land-green',
          'type': 'fill',
          'source': 'shortbread',
          'source-layer': 'land',
          'filter': [
            'in',
            'kind',
            'forest',
            'wood',
            'grass',
            'meadow',
            'park',
            'garden',
            'scrub',
          ],
          'paint': {'fill-color': green},
        },
        {
          'id': 'water-polygons',
          'type': 'fill',
          'source': 'shortbread',
          'source-layer': 'water_polygons',
          'paint': {'fill-color': water},
        },
        {
          'id': 'water-lines',
          'type': 'line',
          'source': 'shortbread',
          'source-layer': 'water_lines',
          'minzoom': 9,
          'paint': {
            'line-color': water,
            'line-width': _width([
              [9, 0.5],
              [14, 2.0],
              [18, 6.0],
            ]),
          },
        },
        {
          'id': 'buildings',
          'type': 'fill',
          'source': 'shortbread',
          'source-layer': 'buildings',
          'minzoom': 13,
          'paint': {'fill-color': building},
        },
        {
          'id': 'streets-casing',
          'type': 'line',
          'source': 'shortbread',
          'source-layer': 'streets',
          'minzoom': 8,
          'layout': {'line-cap': 'round', 'line-join': 'round'},
          'paint': {
            'line-color': roadCase,
            'line-width': _width([
              [8, 1.0],
              [14, 5.0],
              [18, 22.0],
            ]),
          },
        },
        {
          'id': 'streets-minor',
          'type': 'line',
          'source': 'shortbread',
          'source-layer': 'streets',
          'minzoom': 12,
          'filter': ['!in', 'kind', 'motorway', 'trunk', 'primary'],
          'layout': {'line-cap': 'round', 'line-join': 'round'},
          'paint': {
            'line-color': roadFill,
            'line-width': _width([
              [12, 0.8],
              [16, 4.0],
              [18, 14.0],
            ]),
          },
        },
        {
          'id': 'streets-major',
          'type': 'line',
          'source': 'shortbread',
          'source-layer': 'streets',
          'minzoom': 5,
          'filter': ['in', 'kind', 'motorway', 'trunk', 'primary'],
          'layout': {'line-cap': 'round', 'line-join': 'round'},
          'paint': {
            'line-color': major,
            'line-width': _width([
              [5, 0.8],
              [12, 3.0],
              [16, 9.0],
              [18, 20.0],
            ]),
          },
        },
        {
          'id': 'boundaries',
          'type': 'line',
          'source': 'shortbread',
          'source-layer': 'boundaries',
          'paint': {'line-color': boundary, 'line-width': 1.0},
        },
        {
          'id': 'place-labels',
          'type': 'symbol',
          'source': 'shortbread',
          'source-layer': 'place_labels',
          'minzoom': 4,
          'layout': {'text-field': '{name}', 'text-size': 12.0},
          'paint': {
            'text-color': text,
            'text-halo-color': halo,
            'text-halo-width': 1.2,
          },
        },
      ],
    };
  }

  /// The source id a bundled style declares, by schema.
  static String sourceFor(VectorSchema schema) => switch (schema) {
    VectorSchema.protomaps => 'protomaps',
    VectorSchema.openMapTiles => 'openmaptiles',
    VectorSchema.shortbread => 'shortbread',
    VectorSchema.unknown => 'vector',
  };
}
