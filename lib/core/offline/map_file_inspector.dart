import 'dart:convert';
import 'dart:io';

import 'package:car_tracker/core/offline/geo_bounds.dart';
import 'package:car_tracker/core/offline/offline_map_format.dart';
import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:car_tracker/core/offline/vector/vector_schema.dart';
import 'package:flutter/foundation.dart';

/// What an inspected file turned out to be.
///
/// The importer shows this before anything is copied, so the user finds out
/// that their file is an unsupported format *now* rather than by looking at a
/// blank map three weeks later.
@immutable
class MapFileReport {
  const MapFileReport({
    required this.format,
    required this.renderability,
    this.name = '',
    this.sizeBytes = 0,
    this.bounds,
    this.minZoom,
    this.maxZoom,
    this.tileFormat,
    this.content = TileContent.raster,
    this.schema = VectorSchema.unknown,
    this.vectorLayers = const {},
    this.problem,
    this.detail,
  });

  /// A file that could not be used, with the reason.
  const MapFileReport.rejected({
    required this.format,
    required MapProblem this.problem,
    this.name = '',
    this.sizeBytes = 0,
    this.detail,
  }) : renderability = Renderability.unsupported,
       bounds = null,
       minZoom = null,
       maxZoom = null,
       tileFormat = null,
       content = TileContent.raster,
       schema = VectorSchema.unknown,
       vectorLayers = const {};

  final OfflineMapFormat format;
  final Renderability renderability;

  /// The archive's own name, where it carries one.
  final String name;

  final int sizeBytes;

  /// Null when the file declares no coverage.
  final GeoBounds? bounds;

  final int? minZoom;
  final int? maxZoom;

  /// `png`, `jpg`, `pbf`, …, as the archive declares it.
  final String? tileFormat;

  /// Whether the tiles are pictures or geometry.
  final TileContent content;

  /// For a vector archive, which schema its layers belong to.
  final VectorSchema schema;

  /// For a vector archive, the layer names it declares.
  final Set<String> vectorLayers;

  bool get isVector => content == TileContent.vector;

  final MapProblem? problem;

  /// One line of extra explanation for the import sheet.
  final String? detail;

  OfflineMapKind get kind => format.kind;

  bool get canImport => renderability == Renderability.supported;

  bool get hasCoverage => bounds != null && bounds!.isValid;

  @override
  String toString() =>
      'MapFileReport(${format.name}, ${renderability.name}'
      '${problem == null ? '' : ', ${problem!.name}'})';
}

/// Why a file cannot be used as an offline map.
enum MapProblem {
  unreadable,
  notAMap,
  corrupt,
  emptyArchive,
  tileEncodingUnsupported,
  formatNotSupportedYet,
  noGeoreferencing,
  insufficientStorage,
  deleteFailed,

  /// A PMTiles archive written to an older revision of the specification.
  ///
  /// Its own value because it is the opposite of damage: the file is intact,
  /// it is simply v2, and one command turns it into something this app reads.
  pmtilesVersionTooOld,

  /// A valid archive compressed with an algorithm this build has no decoder
  /// for — brotli or zstd, where the reader handles gzip and none.
  compressionUnsupported;

  String get message => switch (this) {
    MapProblem.unreadable => 'That file could not be read.',
    MapProblem.notAMap => 'This file isn’t a map this app can read.',
    MapProblem.corrupt => 'This offline map appears to be damaged.',
    MapProblem.emptyArchive => 'This map archive contains no tiles.',
    MapProblem.tileEncodingUnsupported =>
      'This archive stores its tiles in an image format Flutter cannot '
          'decode. PNG, JPEG and WebP archives work today.',
    MapProblem.formatNotSupportedYet =>
      'This map format isn’t currently supported.',
    MapProblem.noGeoreferencing =>
      'This image has no geographic referencing, so it cannot be placed on '
          'the map.',
    MapProblem.insufficientStorage => 'Not enough storage to import this map.',
    MapProblem.deleteFailed =>
      'This map could not be removed from storage, so it is still taking up '
          'space. Try again, or restart the app and retry.',
    MapProblem.pmtilesVersionTooOld =>
      'This is an older PMTiles file (version 2). Convert it with '
          '“pmtiles convert old.pmtiles new.pmtiles” and import the result.',
    MapProblem.compressionUnsupported =>
      'This archive is compressed with an algorithm this app cannot read. '
          'Gzipped and uncompressed archives work today.',
  };
}

/// Identifies map files by their contents.
///
/// Extensions are a hint and nothing more. `.img` belongs to Garmin maps and
/// to disk images; `.tif` belongs to georeferenced rasters and to
/// photographs; an MBTiles file is a SQLite database whatever it is called.
/// Every decision here is made from bytes, with the extension used only to
/// disambiguate two formats that share a container.
abstract final class MapFileInspector {
  /// SQLite's file header, shared by MBTiles and GeoPackage.
  static const List<int> sqliteMagic = [
    0x53,
    0x51,
    0x4C,
    0x69,
    0x74,
    0x65,
    0x20,
    0x66,
    0x6F,
    0x72,
    0x6D,
    0x61,
    0x74,
    0x20,
    0x33,
    0x00,
  ];

  /// PMTiles v3 spec: the first seven bytes are the ASCII magic.
  static const List<int> pmtilesMagic = [
    0x50,
    0x4D,
    0x54,
    0x69,
    0x6C,
    0x65,
    0x73,
  ];

  /// GeoPackage writes its application id into the SQLite header at 0x44.
  /// 'GPKG' for the current spec, 'GP10'/'GP11' for older releases.
  static const int gpkgApplicationIdOffset = 0x44;

  /// Garmin's container signature, at a fixed offset in the header.
  static const List<int> garminSignature = [
    0x44,
    0x53,
    0x4B,
    0x49,
    0x4D,
    0x47,
  ]; // DSKIMG
  static const List<int> garminDemoSignature = [
    0x44,
    0x53,
    0x44,
    0x49,
    0x4D,
    0x47,
  ]; // DSDIMG
  static const int garminSignatureOffset = 0x10;

  /// Mapsforge writes an ASCII magic at the very start of the file.
  static const String mapsforgeMagic = 'mapsforge binary OSM';

  /// ZIP local file header, which is what a KMZ actually is.
  static const List<int> zipMagic = [0x50, 0x4B, 0x03, 0x04];

  /// How much of the file the sniffer reads. Enough for every signature and
  /// for a look at the opening of an XML document, and small enough that
  /// inspecting a 2 GB archive costs nothing.
  static const int headerBytes = 4096;

  /// Identifies [file] without reading more than [headerBytes] of it.
  ///
  /// Deliberately shallow: this answers "what is this", and the per-format
  /// readers answer "what is in it". Splitting them keeps the expensive work
  /// off files that were never going to be usable.
  static Future<OfflineMapFormat> detect(File file) async {
    final Uint8List head;
    try {
      head = await _readHead(file);
    } catch (_) {
      return OfflineMapFormat.unknown;
    }

    if (head.isEmpty) return OfflineMapFormat.unknown;

    if (_startsWith(head, pmtilesMagic)) return OfflineMapFormat.pmtiles;

    if (_startsWith(head, mapsforgeMagic.codeUnits)) {
      return OfflineMapFormat.mapsforge;
    }

    if (_isOsmPbf(head)) return OfflineMapFormat.osmPbf;

    if (_startsWith(head, sqliteMagic)) {
      return _isGeoPackage(head)
          ? OfflineMapFormat.geoPackage
          : OfflineMapFormat.mbtiles;
    }

    if (_isGarminImg(head)) return OfflineMapFormat.garminImg;

    if (_startsWith(head, zipMagic)) {
      // A KMZ is a ZIP holding a KML. Only the extension distinguishes it
      // from every other ZIP, so this one genuinely needs the hint — but the
      // container is still verified first.
      return _hasExtension(file, 'kmz')
          ? OfflineMapFormat.kmz
          : OfflineMapFormat.unknown;
    }

    final tiff = _tiffKind(head);
    if (tiff != null) return tiff;

    final xml = _xmlKind(head);
    if (xml != null) return xml;

    return OfflineMapFormat.unknown;
  }

  /// TIFF, and whether it carries georeferencing.
  ///
  /// A GeoTIFF is a TIFF with extra tags; a photograph saved as TIFF is not a
  /// map, and importing one would put a picture of somebody's cat under a
  /// route. The two are told apart by the presence of the GeoTIFF tags, not
  /// by the extension.
  static OfflineMapFormat? _tiffKind(Uint8List head) {
    final littleEndian =
        head.length > 4 &&
        head[0] == 0x49 &&
        head[1] == 0x49 &&
        head[2] == 0x2A;
    final bigEndian =
        head.length > 4 &&
        head[0] == 0x4D &&
        head[1] == 0x4D &&
        head[3] == 0x2A;

    if (!littleEndian && !bigEndian) return null;

    return _hasGeoTiffTag(head, littleEndian: littleEndian)
        ? OfflineMapFormat.geoTiff
        : OfflineMapFormat.plainTiff;
  }

  /// Looks for the GeoTIFF tags in the first IFD.
  ///
  /// 33922 ModelTiepoint, 33550 ModelPixelScale, 34264 ModelTransformation,
  /// 34735 GeoKeyDirectory. Any one of them means the raster is placed on the
  /// earth; none of them means it is just an image.
  static bool _hasGeoTiffTag(Uint8List head, {required bool littleEndian}) {
    const geoTags = {33550, 33922, 34264, 34735};

    final data = ByteData.sublistView(head);
    final endian = littleEndian ? Endian.little : Endian.big;

    final ifdOffset = data.getUint32(4, endian);
    if (ifdOffset + 2 > head.length) return false;

    final entryCount = data.getUint16(ifdOffset, endian);
    // A plausible IFD. A wild count means this is not the file it claims.
    if (entryCount == 0 || entryCount > 512) return false;

    for (var i = 0; i < entryCount; i++) {
      final entry = ifdOffset + 2 + i * 12;
      if (entry + 2 > head.length) break;

      if (geoTags.contains(data.getUint16(entry, endian))) return true;
    }

    return false;
  }

  /// KML and GPX are both XML; the root element decides which.
  static OfflineMapFormat? _xmlKind(Uint8List head) {
    final text = _asText(head);
    if (text == null) return null;

    final lower = text.toLowerCase();
    if (!lower.contains('<')) return null;

    if (lower.contains('<kml')) return OfflineMapFormat.kml;
    if (lower.contains('<gpx')) return OfflineMapFormat.gpx;

    return null;
  }

  /// Garmin IMG, including the obfuscated variety.
  ///
  /// Byte 0x00 is an XOR key: when it is non-zero every byte of the file has
  /// been XORed with it, so the signature has to be de-obfuscated before it
  /// can be compared. Checking only the plain form would miss a large share of
  /// real Garmin maps.
  static bool _isGarminImg(Uint8List head) {
    if (head.length < garminSignatureOffset + garminSignature.length) {
      return false;
    }

    final key = head[0];

    bool matches(List<int> signature) {
      for (var i = 0; i < signature.length; i++) {
        if ((head[garminSignatureOffset + i] ^ key) != signature[i]) {
          return false;
        }
      }
      return true;
    }

    return matches(garminSignature) || matches(garminDemoSignature);
  }

  /// Raw OpenStreetMap PBF.
  ///
  /// The format opens with a four-byte big-endian length, then a protobuf
  /// `BlobHeader` whose first field is the ASCII type — `OSMHeader` for the
  /// first blob of every well-formed file. Both are checked: the length alone
  /// would match almost anything, and the string alone could appear in any
  /// file that happened to contain it.
  ///
  /// Worth detecting precisely because it is *not* a map. Somebody who
  /// downloads `india.osm.pbf` has downloaded the raw data a map is built
  /// from, and deserves to be told that rather than left with a blank screen.
  static bool _isOsmPbf(Uint8List head) {
    if (head.length < 16) return false;

    final headerLength = ByteData.sublistView(head).getUint32(0, Endian.big);
    // Real BlobHeaders are tens of bytes. The spec caps them at 64 KiB.
    if (headerLength < 8 || headerLength > 64 * 1024) return false;

    const type = 'OSMHeader';
    final limit = (4 + headerLength).clamp(0, head.length);
    if (limit < 4 + type.length) return false;

    for (var start = 4; start + type.length <= limit; start++) {
      var matched = true;
      for (var i = 0; i < type.length; i++) {
        if (head[start + i] != type.codeUnitAt(i)) {
          matched = false;
          break;
        }
      }
      if (matched) return true;
    }

    return false;
  }

  /// GeoPackage stamps an application id into the SQLite header.
  static bool _isGeoPackage(Uint8List head) {
    if (head.length < gpkgApplicationIdOffset + 4) return false;

    final id = String.fromCharCodes(
      head.sublist(gpkgApplicationIdOffset, gpkgApplicationIdOffset + 4),
    );

    return id == 'GPKG' || id == 'GP10' || id == 'GP11';
  }

  static Future<Uint8List> _readHead(File file) async {
    final handle = await file.open();
    try {
      return await handle.read(headerBytes);
    } finally {
      await handle.close();
    }
  }

  static bool _startsWith(Uint8List bytes, List<int> magic) {
    if (bytes.length < magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (bytes[i] != magic[i]) return false;
    }
    return true;
  }

  static bool _hasExtension(File file, String extension) =>
      file.path.toLowerCase().endsWith('.$extension');

  /// Decodes as UTF-8 only when the bytes really are text.
  static String? _asText(Uint8List bytes) {
    try {
      return utf8.decode(bytes, allowMalformed: false);
    } on FormatException {
      return null;
    }
  }
}
