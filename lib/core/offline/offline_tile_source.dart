import 'dart:async';
import 'dart:typed_data';

import 'package:car_tracker/core/offline/geo_bounds.dart';
import 'package:car_tracker/core/offline/map_file_inspector.dart';
import 'package:car_tracker/core/offline/offline_map_format.dart';
import 'package:car_tracker/core/offline/vector/vector_schema.dart';

/// One offline archive, opened and ready to serve tiles.
///
/// The single seam between "how a format is stored" and "how the app draws a
/// map". Everything above this line — the tile layer, Home, Trip Details, the
/// settings UI — deals in [OfflineTileSource] and never learns whether the
/// bytes came from SQLite, a PMTiles directory, or one day something else.
/// Adding a format means adding one implementation here.
abstract class OfflineTileSource {
  /// What this source is, for the UI.
  OfflineMapFormat get format;

  /// Whether the tiles are pictures or geometry.
  ///
  /// The same container holds both: an MBTiles file is a raster archive or a
  /// vector one depending on a metadata row, and a PMTiles file on a header
  /// byte. It is the single most important thing to know about an archive,
  /// because raster tiles are decoded and drawn while vector tiles have to be
  /// interpreted through a style — two entirely different renderers.
  TileContent get content => TileContent.raster;

  /// The `source-layer` names a vector archive declares, lower-cased.
  ///
  /// Empty for a raster archive, and empty for a vector archive that declares
  /// no `vector_layers` metadata — which is legal and means the schema has to
  /// be treated as unknown.
  Set<String> get vectorLayers => const {};

  /// The schema those layer names belong to.
  VectorSchema get schema => VectorSchema.identify(vectorLayers);

  /// The area the archive declares, or null when it declares none.
  GeoBounds? get bounds;

  int get minZoom;
  int get maxZoom;

  /// `png`, `jpg`, `webp`. Never `pbf`: a source that only holds vector tiles
  /// must refuse to open rather than serve bytes nothing can draw.
  String get tileFormat;

  /// The archive's own name, where it has one.
  String get name;

  /// Raw tile bytes, or null when the archive has no tile there.
  ///
  /// A missing tile is normal — archives are not dense — and must not be an
  /// error. The layer draws nothing and the map shows through.
  Future<Uint8List?> tile(int z, int x, int y);

  /// Releases file handles and database connections.
  Future<void> close();

  /// Whether this source can serve anything at [zoom] inside its bounds.
  bool coversZoom(int zoom) => zoom >= minZoom && zoom <= maxZoom;
}

/// Whether an archive's tiles are images or geometry.
enum TileContent {
  /// PNG, JPEG or WebP pictures of the ground. Decoded and drawn directly.
  raster,

  /// Mapbox Vector Tiles: geometry and attributes, with no appearance of
  /// their own. Drawn only in combination with a style.
  vector;

  String get label => switch (this) {
    TileContent.raster => 'Raster',
    TileContent.vector => 'Vector',
  };
}

/// The tile encodings the app can actually put on screen.
///
/// Short on purpose, and checked rather than assumed. Flutter's image decoder
/// handles PNG, JPEG and WebP on every platform this app ships to; it has no
/// AVIF decoder, and AVIF is a legitimate PMTiles tile type. An archive whose
/// tiles cannot be decoded is refused at import, where the user can still go
/// and find a different file, rather than imported and discovered blank.
const Set<String> drawableTileFormats = {'png', 'jpg', 'jpeg', 'webp'};

/// Raised when an archive cannot be opened.
///
/// Carries a [MapProblem] rather than a string so the UI can say the same
/// thing everywhere, and so a damaged file and an unsupported one are
/// distinguishable.
class OfflineMapException implements Exception {
  const OfflineMapException(this.problem, [this.detail]);

  final MapProblem problem;
  final String? detail;

  @override
  String toString() =>
      'OfflineMapException(${problem.name}${detail == null ? '' : ': $detail'})';
}

/// Converts between XYZ and TMS row numbering.
///
/// MBTiles is TMS: row 0 is the *bottom* of the world, while flutter_map and
/// every XYZ server count from the top. Getting this backwards produces a map
/// that looks plausible and is vertically mirrored, which is worse than one
/// that does not draw at all. Its own function so it can be asserted directly
/// rather than inferred from a rendered tile.
int flipTmsRow(int y, int zoom) => (1 << zoom) - 1 - y;
