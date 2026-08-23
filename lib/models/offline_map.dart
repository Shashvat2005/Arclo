import 'package:car_tracker/core/offline/geo_bounds.dart';
import 'package:car_tracker/core/offline/offline_map_format.dart';
import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:car_tracker/core/offline/vector/map_style_sheet.dart';
import 'package:car_tracker/core/offline/vector/vector_schema.dart';
import 'package:car_tracker/database/database_constants.dart';
import 'package:latlong2/latlong.dart';

/// How an offline map came to be on the device.
///
/// Kept apart because they mean different things to the user and carry
/// different expectations: a map they chose a file for is theirs, a region the
/// app downloaded is the app's to re-download, and neither is the same as a
/// tile that happened to be cached because they once looked at it.
enum OfflineMapOrigin {
  /// The user picked a file.
  imported,

  /// The app downloaded a region.
  downloaded;

  String get label => switch (this) {
    OfflineMapOrigin.imported => 'Imported',
    OfflineMapOrigin.downloaded => 'Downloaded',
  };

  static OfflineMapOrigin fromName(String? name) =>
      OfflineMapOrigin.values.firstWhere(
        (origin) => origin.name == name,
        orElse: () => OfflineMapOrigin.imported,
      );
}

/// Whether the map is currently usable.
enum OfflineMapStatus {
  /// The file is present and opened cleanly the last time it was checked.
  ready,

  /// Registered, but the file is gone — moved, deleted, or on a volume that
  /// is no longer mounted.
  missing,

  /// Present but unreadable.
  damaged,

  /// An import or download that never finished.
  incomplete;

  String get label => switch (this) {
    OfflineMapStatus.ready => 'Available Offline',
    OfflineMapStatus.missing => 'File missing',
    OfflineMapStatus.damaged => 'Damaged',
    OfflineMapStatus.incomplete => 'Incomplete',
  };

  String get message => switch (this) {
    OfflineMapStatus.ready => '',
    OfflineMapStatus.missing => 'The offline map file is no longer available.',
    OfflineMapStatus.damaged => 'This offline map appears to be damaged.',
    OfflineMapStatus.incomplete =>
      'This map was not finished importing and cannot be used.',
  };

  bool get isUsable => this == OfflineMapStatus.ready;

  static OfflineMapStatus fromName(String? name) =>
      OfflineMapStatus.values.firstWhere(
        (status) => status.name == name,
        orElse: () => OfflineMapStatus.ready,
      );
}

/// One offline map, as the app knows it.
///
/// Metadata only. The archive itself stays where it was put and is read in
/// place — a multi-gigabyte file has no business inside the app's database,
/// and copying one twice is a minute of the user's time and a duplicate of
/// their storage.
class OfflineMap {
  const OfflineMap({
    this.id,
    required this.name,
    required this.format,
    required this.origin,
    required this.path,
    required this.sizeBytes,
    required this.createdAt,
    this.bounds,
    this.minZoom,
    this.maxZoom,
    this.tileFormat,
    this.source,
    this.status = OfflineMapStatus.ready,
    this.content = TileContent.raster,
    this.schema = VectorSchema.unknown,
    this.styleId,
    this.styleJson,
  });

  final int? id;

  /// What the user calls it. Editable; defaults to the archive's own name.
  final String name;

  final OfflineMapFormat format;
  final OfflineMapOrigin origin;

  /// Absolute path to the archive.
  final String path;

  final int sizeBytes;
  final DateTime createdAt;

  /// Declared coverage. Null means the archive did not say, which is treated
  /// as "might cover anything" rather than "covers nothing" — see
  /// [coversLocation].
  final GeoBounds? bounds;

  final int? minZoom;
  final int? maxZoom;

  /// `png`, `jpg`, `webp`.
  final String? tileFormat;

  /// Where a downloaded region came from, e.g. `OpenStreetMap`.
  final String? source;

  final OfflineMapStatus status;

  /// Pictures or geometry.
  final TileContent content;

  /// For a vector archive, the schema its layers belong to.
  final VectorSchema schema;

  /// The style the user chose, or null for "whatever suits the schema".
  ///
  /// Null rather than the resolved default, so a bundled style that improves
  /// in a later release reaches maps imported before it existed.
  final String? styleId;

  /// A style document the user supplied for this archive.
  ///
  /// The escape hatch that makes a custom-schema archive usable: no bundled
  /// style can know what its layers are called, but the person who built it
  /// does.
  final String? styleJson;

  bool get isVector => content == TileContent.vector;

  /// The style this archive would be drawn with, if any.
  ///
  /// A style the user supplied for this archive wins: they went and found it
  /// for this file, which is a stronger signal than any schema guess.
  MapStyleSheet? get style {
    final custom = styleJson;
    if (custom != null && custom.isNotEmpty) {
      // Cached: this getter is reached from `MapSettingsService.config`,
      // which every map widget reads while building a frame, and a style
      // document is not cheap to decode. The id carries a hash of the
      // document so replacing a style is a different sheet — and so the tile
      // layer, which holds its parsed theme against the sheet id, rebuilds
      // the theme instead of drawing the old one.
      final (sheet, _) = MapStyleSheet.parseCached(
        custom,
        id: 'custom-$id-${custom.hashCode}',
        label: 'Custom style',
      );
      if (sheet != null) return sheet;
    }

    return BundledStyles.byId(styleId) ?? BundledStyles.defaultFor(schema);
  }

  /// Whether the archive can actually be drawn right now.
  ///
  /// A raster archive needs only itself. A vector archive is geometry with no
  /// appearance: without a style there is genuinely nothing to draw, and
  /// saying "ready" would be a promise of a blank screen.
  bool get isUsable => status.isUsable && (!isVector || style != null);

  /// Why a vector archive cannot be drawn, when that is the reason.
  bool get needsStyle => status.isUsable && isVector && style == null;

  /// Whether this map claims to cover [point].
  ///
  /// An archive with no declared bounds is given the benefit of the doubt: it
  /// may well be a world map, and refusing to try would leave the user with
  /// nothing. An archive that *does* declare bounds is held to them, because
  /// drawing a map of Dubai over a drive in Salalah is worse than drawing no
  /// map at all.
  bool coversLocation(LatLng point) {
    final area = bounds;
    if (area == null || !area.isValid) return true;
    return area.contains(point);
  }

  /// Whether the archive holds anything at [zoom].
  bool coversZoom(int zoom) {
    final lo = minZoom;
    final hi = maxZoom;
    if (lo == null || hi == null) return true;
    return zoom >= lo && zoom <= hi;
  }

  String get zoomLabel {
    final lo = minZoom;
    final hi = maxZoom;
    if (lo == null || hi == null) return 'Unknown';
    return '$lo–$hi';
  }

  /// "842 MB", "1.8 GB".
  String get sizeLabel => formatBytes(sizeBytes);

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';

    const kb = 1024.0;
    const mb = kb * 1024;
    const gb = mb * 1024;

    if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
    if (bytes >= mb) return '${(bytes / mb).round()} MB';
    return '${(bytes / kb).round()} KB';
  }

  OfflineMap copyWith({
    int? id,
    String? name,
    OfflineMapStatus? status,
    int? sizeBytes,
    String? styleId,
    String? styleJson,
  }) {
    return OfflineMap(
      id: id ?? this.id,
      name: name ?? this.name,
      content: content,
      schema: schema,
      styleId: styleId ?? this.styleId,
      styleJson: styleJson ?? this.styleJson,
      format: format,
      origin: origin,
      path: path,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      createdAt: createdAt,
      bounds: bounds,
      minZoom: minZoom,
      maxZoom: maxZoom,
      tileFormat: tileFormat,
      source: source,
      status: status ?? this.status,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      DatabaseConstants.offlineMapId: id,
      DatabaseConstants.offlineMapName: name,
      DatabaseConstants.offlineMapFormat: format.name,
      DatabaseConstants.offlineMapOrigin: origin.name,
      DatabaseConstants.offlineMapPath: path,
      DatabaseConstants.offlineMapSizeBytes: sizeBytes,
      DatabaseConstants.offlineMapCreatedAt: createdAt.millisecondsSinceEpoch,
      DatabaseConstants.offlineMapBounds: bounds?.storageValue,
      DatabaseConstants.offlineMapMinZoom: minZoom,
      DatabaseConstants.offlineMapMaxZoom: maxZoom,
      DatabaseConstants.offlineMapTileFormat: tileFormat,
      DatabaseConstants.offlineMapSource: source,
      DatabaseConstants.offlineMapStatus: status.name,
      DatabaseConstants.offlineMapContent: content.name,
      DatabaseConstants.offlineMapSchema: schema.name,
      DatabaseConstants.offlineMapStyleId: styleId,
      DatabaseConstants.offlineMapStyleJson: styleJson,
    };
  }

  factory OfflineMap.fromMap(Map<String, dynamic> map) {
    return OfflineMap(
      id: map[DatabaseConstants.offlineMapId] as int?,
      name: (map[DatabaseConstants.offlineMapName] ?? '') as String,
      format: OfflineMapFormat.values.firstWhere(
        (f) => f.name == map[DatabaseConstants.offlineMapFormat],
        orElse: () => OfflineMapFormat.unknown,
      ),
      origin: OfflineMapOrigin.fromName(
        map[DatabaseConstants.offlineMapOrigin] as String?,
      ),
      path: (map[DatabaseConstants.offlineMapPath] ?? '') as String,
      sizeBytes: (map[DatabaseConstants.offlineMapSizeBytes] ?? 0) as int,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (map[DatabaseConstants.offlineMapCreatedAt] ?? 0) as int,
      ),
      bounds: GeoBounds.tryParse(
        map[DatabaseConstants.offlineMapBounds] as String?,
      ),
      minZoom: map[DatabaseConstants.offlineMapMinZoom] as int?,
      maxZoom: map[DatabaseConstants.offlineMapMaxZoom] as int?,
      tileFormat: map[DatabaseConstants.offlineMapTileFormat] as String?,
      source: map[DatabaseConstants.offlineMapSource] as String?,
      status: OfflineMapStatus.fromName(
        map[DatabaseConstants.offlineMapStatus] as String?,
      ),
      content: map[DatabaseConstants.offlineMapContent] == 'vector'
          ? TileContent.vector
          : TileContent.raster,
      schema: VectorSchema.fromName(
        map[DatabaseConstants.offlineMapSchema] as String?,
      ),
      styleId: map[DatabaseConstants.offlineMapStyleId] as String?,
      styleJson: map[DatabaseConstants.offlineMapStyleJson] as String?,
    );
  }

  /// Never prints [path]: a file path can carry the user's name, and it ends
  /// up in log lines while debugging an import.
  @override
  String toString() =>
      'OfflineMap($id, $name, ${format.name}, ${content.name}, '
      '${status.name})';
}
