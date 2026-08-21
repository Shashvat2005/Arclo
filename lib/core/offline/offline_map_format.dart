/// The offline map file formats the importer can recognise.
///
/// Recognising a format and being able to *draw* it are separate questions,
/// and this enum keeps them apart. Every value here can be identified from the
/// bytes on disk; [renderability] says what the app can actually do with it.
/// A format the app cannot draw is still worth naming, because "Garmin IMG,
/// not supported yet" is a useful answer and "unknown file" is not.
enum OfflineMapFormat {
  /// SQLite tile archive. The app's primary offline basemap format.
  mbtiles(
    label: 'MBTiles',
    description: 'SQLite tile archive.',
    extensions: ['mbtiles'],
  ),

  /// Single-file cloud-optimised tile archive.
  pmtiles(
    label: 'PMTiles',
    description: 'Single-file tile archive.',
    extensions: ['pmtiles'],
  ),

  /// Mapsforge's binary vector map format, used by OsmAnd-style offline apps.
  mapsforge(
    label: 'Mapsforge',
    description: 'Binary vector map.',
    extensions: ['map'],
  ),

  /// Raw OpenStreetMap data. Not a map: the input a map is built from.
  osmPbf(
    label: 'OSM PBF',
    description: 'Raw OpenStreetMap data, before any map is built from it.',
    extensions: ['pbf', 'osm.pbf'],
  ),

  /// Garmin's proprietary vector map container.
  garminImg(
    label: 'Garmin IMG',
    description: 'Garmin vector map.',
    extensions: ['img'],
  ),

  /// OGC GeoPackage. A SQLite container that may hold tiles, vectors, or both.
  geoPackage(
    label: 'GeoPackage',
    description: 'OGC container for tiles and vector layers.',
    extensions: ['gpkg'],
  ),

  /// Georeferenced raster.
  geoTiff(
    label: 'GeoTIFF',
    description: 'Georeferenced raster image.',
    extensions: ['tif', 'tiff'],
  ),

  /// A TIFF with no georeferencing — a picture, not a map.
  plainTiff(
    label: 'TIFF image',
    description: 'An image with no geographic referencing.',
    extensions: ['tif', 'tiff'],
  ),

  kml(label: 'KML', description: 'Placemarks and shapes.', extensions: ['kml']),

  kmz(label: 'KMZ', description: 'Compressed KML.', extensions: ['kmz']),

  gpx(
    label: 'GPX',
    description: 'Recorded tracks, routes and waypoints.',
    extensions: ['gpx'],
  ),

  /// Recognised as none of the above.
  unknown(label: 'Unknown', description: 'Unrecognised file.', extensions: []);

  const OfflineMapFormat({
    required this.label,
    required this.description,
    required this.extensions,
  });

  final String label;
  final String description;

  /// Extensions this format usually carries.
  ///
  /// Supporting information only. Detection reads the file's contents,
  /// because `.img` is the extension of both a Garmin map and a disk image,
  /// and `.tif` is the extension of both a georeferenced raster and a
  /// photograph.
  final List<String> extensions;

  /// What this format is, once decoded.
  OfflineMapKind get kind => switch (this) {
    OfflineMapFormat.mbtiles ||
    OfflineMapFormat.pmtiles ||
    OfflineMapFormat.garminImg ||
    OfflineMapFormat.mapsforge ||
    OfflineMapFormat.geoPackage ||
    OfflineMapFormat.geoTiff => OfflineMapKind.basemap,
    OfflineMapFormat.kml ||
    OfflineMapFormat.kmz ||
    OfflineMapFormat.gpx => OfflineMapKind.overlay,
    // Raw OSM data is neither: it holds every road in the region and no
    // instruction for drawing any of them. Calling it a basemap would be the
    // single most misleading thing this enum could say.
    OfflineMapFormat.osmPbf ||
    OfflineMapFormat.plainTiff ||
    OfflineMapFormat.unknown => OfflineMapKind.unusable,
  };
}

/// What an imported file is for.
///
/// A GPX track is not a basemap, and calling it one would put a route where a
/// map should be. Kept explicit so the library can group them honestly.
enum OfflineMapKind {
  /// Can stand alone as the map under the route.
  basemap,

  /// Draws on top of a basemap. Never replaces one.
  overlay,

  /// Not a map at all.
  unusable;

  String get label => switch (this) {
    OfflineMapKind.basemap => 'Offline Basemap',
    OfflineMapKind.overlay => 'Overlay',
    OfflineMapKind.unusable => 'Not a map',
  };
}

/// Whether the app can draw a given file, and if not, why not.
enum Renderability {
  /// Fully supported: it will draw.
  supported,

  /// Correctly identified, but this build cannot draw it.
  ///
  /// Deliberately distinct from [Rejection]: the file is fine, the app is the
  /// limitation, and saying so is more useful than calling the file bad.
  recognisedNotSupported,

  /// The file is not usable as a map at all.
  unsupported,
}
