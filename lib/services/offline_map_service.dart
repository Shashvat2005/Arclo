import 'dart:async';
import 'dart:io';

import 'package:car_tracker/core/offline/map_file_inspector.dart';
import 'package:car_tracker/core/offline/mbtiles_source.dart';
import 'package:car_tracker/core/offline/offline_map_format.dart';
import 'package:car_tracker/core/offline/offline_map_selection.dart';
import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:car_tracker/core/offline/pmtiles_source.dart';
import 'package:car_tracker/database/dao/offline_map_dao.dart';
import 'package:car_tracker/models/offline_map.dart';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart' as path_provider;

/// The result of looking at a file the user picked.
@immutable
class ImportCandidate {
  const ImportCandidate({
    required this.sourcePath,
    required this.suggestedName,
    required this.report,
  });

  final String sourcePath;
  final String suggestedName;
  final MapFileReport report;

  bool get canImport => report.canImport;
}

/// Owns the offline maps on this device.
///
/// Nothing in the tracking pipeline talks to this, and it talks to nothing in
/// the tracking pipeline. That is deliberate and load-bearing: an import that
/// fails, an archive that is corrupt, or a map that cannot be found must all
/// be survivable while a trip is recording, and the only way to guarantee that
/// is for the recorder never to ask.
class OfflineMapService extends ChangeNotifier {
  OfflineMapService._({
    OfflineMapDao? dao,
    Directory? storage,
    OfflineTileSource Function(OfflineTileSource)? wrapSource,
  }) : _dao = dao ?? OfflineMapDao(),
       _storageOverride = storage,
       _wrapSource = wrapSource;

  static final OfflineMapService instance = OfflineMapService._();

  /// An isolated instance for tests.
  @visibleForTesting
  factory OfflineMapService.forTesting({
    OfflineMapDao? dao,
    Directory? storage,
    OfflineTileSource Function(OfflineTileSource)? wrapSource,
  }) => OfflineMapService._(dao: dao, storage: storage, wrapSource: wrapSource);

  final OfflineMapDao _dao;
  final OfflineTileSource Function(OfflineTileSource)? _wrapSource;
  final Directory? _storageOverride;

  /// The directory imported archives are copied into.
  ///
  /// Inside the app's own storage so the file survives the picker's temporary
  /// copy being cleaned up, and so deleting a map actually frees the space.
  static const String storageFolder = 'offline_maps';

  List<OfflineMap> _maps = const [];
  bool _loaded = false;

  /// Sources kept open between tiles, keyed by map id.
  ///
  /// Opening an archive per tile would mean thousands of file opens a minute.
  /// Closed when the map is deleted or the service is disposed.
  final Map<int, OfflineTileSource> _open = {};

  List<OfflineMap> get maps => List.unmodifiable(_maps);

  bool get isLoaded => _loaded;

  List<OfflineMap> get usableMaps =>
      _maps.where((map) => map.isUsable).toList();

  List<OfflineMap> get basemaps =>
      _maps.where((map) => map.format.kind == OfflineMapKind.basemap).toList();

  /// How much storage the archives actually occupy.
  ///
  /// A map whose file has gone is not counted. Its recorded size was true
  /// when it was imported and is not true now, and "3.4 GB used" for bytes
  /// that are no longer on the device sends the user hunting for space that
  /// was already free. Every other map's size was measured from the file
  /// itself at import, so no scan is needed to be accurate.
  int get totalBytes => _maps
      .where((map) => map.status != OfflineMapStatus.missing)
      .fold<int>(0, (sum, map) => sum + map.sizeBytes);

  String get totalSizeLabel => OfflineMap.formatBytes(totalBytes);

  Future<void> load() async {
    try {
      _maps = await _dao.getAll();
    } catch (e) {
      debugPrint('Could not read offline maps: $e');
      _maps = const [];
    }

    _loaded = true;
    notifyListeners();
  }

  /// Re-checks that every registered archive is still there and still opens.
  ///
  /// Files move, volumes unmount, and iOS clears containers. A registry that
  /// insists a deleted file is "Available Offline" is worse than one that
  /// admits it is gone.
  Future<void> verifyAll() async {
    var changed = false;

    for (final map in _maps) {
      final status = await _statusOf(map);
      if (status == map.status) continue;

      final id = map.id;
      if (id == null) continue;

      await _dao.setStatus(id, status);
      changed = true;
    }

    if (changed) await load();
  }

  Future<OfflineMapStatus> _statusOf(OfflineMap map) async {
    final file = File(map.path);
    if (!file.existsSync()) return OfflineMapStatus.missing;

    // Already open and serving tiles: that is the strongest evidence of
    // readability there is, and re-opening it would be pointless work.
    final id = map.id;
    if (id != null && _open.containsKey(id)) return OfflineMapStatus.ready;

    // Opening is the only honest test of readability, and it is cheap: both
    // readers touch a header and a metadata table, not the archive body.
    // Deliberately uncached — a verification pass closes what it opens, and
    // leaving a closed source in the cache would blank the map that is
    // currently on screen.
    OfflineTileSource? source;
    try {
      source = await _openUncached(map);
      return source == null ? OfflineMapStatus.damaged : OfflineMapStatus.ready;
    } catch (_) {
      return OfflineMapStatus.damaged;
    } finally {
      await source?.close();
    }
  }

  /// Inspects a file the user picked, without importing it.
  ///
  /// The whole point of the two-step flow: the user finds out that their
  /// Garmin map cannot be drawn *before* two gigabytes are copied.
  Future<ImportCandidate> inspect(String path) async {
    final file = File(path);
    final name = p.basenameWithoutExtension(path);

    if (!file.existsSync()) {
      return ImportCandidate(
        sourcePath: path,
        suggestedName: name,
        report: const MapFileReport.rejected(
          format: OfflineMapFormat.unknown,
          problem: MapProblem.unreadable,
        ),
      );
    }

    final size = await file.length();
    final format = await MapFileInspector.detect(file);

    final report = switch (format) {
      OfflineMapFormat.mbtiles => await MbTilesSource.inspect(path, size),
      OfflineMapFormat.pmtiles => await PmTilesSource.inspect(path, size),
      _ => _unsupported(format, size),
    };

    return ImportCandidate(
      sourcePath: path,
      suggestedName: report.name.isNotEmpty ? report.name : name,
      report: report,
    );
  }

  /// A correctly identified format this build cannot draw.
  ///
  /// Deliberately says which format it is. "Garmin IMG isn't supported yet" is
  /// a useful answer; "unsupported file" sends the user looking for a problem
  /// with their download.
  MapFileReport _unsupported(OfflineMapFormat format, int size) {
    final problem = switch (format) {
      OfflineMapFormat.plainTiff => MapProblem.noGeoreferencing,
      OfflineMapFormat.unknown => MapProblem.notAMap,
      _ => MapProblem.formatNotSupportedYet,
    };

    return MapFileReport(
      format: format,
      renderability: format == OfflineMapFormat.unknown
          ? Renderability.unsupported
          : Renderability.recognisedNotSupported,
      sizeBytes: size,
      problem: problem,
      detail: _detailFor(format),
    );
  }

  String? _detailFor(OfflineMapFormat format) => switch (format) {
    OfflineMapFormat.osmPbf =>
      'This is the raw OpenStreetMap data a map is built from, not a map. It '
          'has to be converted into an MBTiles, PMTiles or Mapsforge file on '
          'a computer before any app can draw it.',
    OfflineMapFormat.mapsforge =>
      'Mapsforge maps are recognised. Drawing one needs a renderer that keeps '
          'labels upright while the map rotates, which this app does not have '
          'yet.',
    OfflineMapFormat.garminImg =>
      'Garmin IMG is a proprietary vector format. The file is recognised, '
          'but drawing it needs a vector renderer this app does not have.',
    OfflineMapFormat.geoPackage =>
      'GeoPackage is recognised. Only its tile pyramids could be drawn here, '
          'and reading them is not implemented yet.',
    OfflineMapFormat.geoTiff =>
      'Georeferenced rasters need reprojection before they can be drawn on a '
          'web-mercator map.',
    OfflineMapFormat.kml || OfflineMapFormat.kmz || OfflineMapFormat.gpx =>
      'This is overlay data, not a basemap. Overlay import is not available '
          'yet.',
    _ => null,
  };

  /// Copies [candidate] into the app's storage and registers it.
  ///
  /// The copy is streamed, and a failure part-way through removes the partial
  /// file rather than leaving a half-map occupying gigabytes.
  Future<OfflineMap?> import(
    ImportCandidate candidate, {
    String? name,
    void Function(double progress)? onProgress,
  }) async {
    if (!candidate.canImport) return null;

    final directory = await _storageDirectory();
    final target = File(
      p.join(directory.path, _uniqueFileName(directory, candidate.sourcePath)),
    );

    try {
      await _copy(File(candidate.sourcePath), target, onProgress);
    } on FileSystemException catch (e) {
      await _discard(target);

      // ENOSPC. There is no portable way to ask how much room is left before
      // starting, so running out is detected where it actually happens —
      // which is also the only place the answer is certain.
      if (e.osError?.errorCode == 28) {
        throw const OfflineMapException(MapProblem.insufficientStorage);
      }
      throw OfflineMapException(MapProblem.unreadable, e.message);
    } catch (_) {
      await _discard(target);
      rethrow;
    }

    final report = candidate.report;
    final map = OfflineMap(
      name: (name ?? candidate.suggestedName).trim().isEmpty
          ? 'Offline map'
          : (name ?? candidate.suggestedName).trim(),
      format: report.format,
      origin: OfflineMapOrigin.imported,
      path: target.path,
      sizeBytes: await target.length(),
      createdAt: DateTime.now(),
      bounds: report.bounds,
      minZoom: report.minZoom,
      maxZoom: report.maxZoom,
      tileFormat: report.tileFormat,
      content: report.content,
      schema: report.schema,
    );

    final id = await _dao.insert(map);
    await load();

    return _maps.where((m) => m.id == id).firstOrNull;
  }

  /// Chooses which style a vector archive is drawn with.
  ///
  /// Null restores the default for the archive's schema. Only meaningful for
  /// a vector archive: a raster one carries its own appearance.
  Future<void> setStyle(int id, {String? styleId, String? styleJson}) async {
    await _dao.setStyle(id, styleId: styleId, styleJson: styleJson);
    await load();
  }

  Future<void> rename(int id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;

    await _dao.rename(id, trimmed);
    await load();
  }

  /// Removes the registration and the file.
  ///
  /// The file first, and the row only if the file actually went. Deleting the
  /// row regardless would report "3.4 GB freed" while 3.4 GB sat on disk with
  /// nothing in the app able to find it again — storage the user could only
  /// reclaim by reinstalling. A file that was already gone is not a failure:
  /// there is nothing left to free, and the row should go.
  ///
  /// Throws [OfflineMapException] when the archive is still there afterwards.
  Future<void> delete(int id) async {
    final map = _maps.where((m) => m.id == id).firstOrNull;

    await _closeSource(id);

    if (map != null) {
      final file = File(map.path);
      if (file.existsSync()) {
        try {
          await file.delete();
        } catch (e) {
          debugPrint('Could not delete an offline map file: $e');
          // The registration stays untouched, so the map is still listed,
          // still deletable, and still counted against storage — all of which
          // are true. Deliberately without a reload: nothing in the database
          // changed, and a read here would be one more thing to fail before
          // the caller ever hears why the delete did not happen.
          throw OfflineMapException(
            MapProblem.deleteFailed,
            e is FileSystemException ? e.osError?.message : null,
          );
        }
      }
    }

    await _dao.delete(id);
    await load();
  }

  /// Deletes every map, reporting how many could not be removed.
  ///
  /// One failure does not abandon the rest: the user asked for the space
  /// back, and getting most of it is better than getting none.
  Future<int> deleteAllReportingFailures() async {
    var failed = 0;

    for (final map in List.of(_maps)) {
      final id = map.id;
      if (id == null) continue;

      try {
        await delete(id);
      } on OfflineMapException {
        failed++;
      }
    }

    return failed;
  }

  Future<void> deleteAll() => deleteAllReportingFailures();

  /// Deletes archives in the storage folder that no row refers to.
  ///
  /// The residue of an import that was interrupted between the copy and the
  /// insert. Invisible in the UI and potentially gigabytes.
  Future<int> cleanUpOrphans() async {
    final directory = await _storageDirectory();
    if (!directory.existsSync()) return 0;

    final known = _maps.map((map) => map.path).toSet();
    var removed = 0;

    for (final entity in directory.listSync()) {
      if (entity is! File || known.contains(entity.path)) continue;

      try {
        await entity.delete();
        removed++;
      } catch (e) {
        debugPrint('Could not remove orphaned map file: $e');
      }
    }

    return removed;
  }

  /// The map to draw at [location], honouring an explicit choice.
  OfflineMap? mapFor({LatLng? location, int? zoom, int? preferredId}) {
    return OfflineMapSelection.choose(
      maps: _maps,
      location: location,
      zoom: zoom,
      preferredId: preferredId,
    );
  }

  /// Opens [map] for reading, reusing an already-open source.
  ///
  /// Returns null rather than throwing: a map that will not open is a blank
  /// rectangle, and every caller is on a screen that has other things to draw.
  Future<OfflineTileSource?> openSource(OfflineMap map) async {
    final id = map.id;
    if (id != null && _open.containsKey(id)) return _open[id];

    final opened = await _openUncached(map);
    if (opened == null) return null;
    final source = _wrapSource?.call(opened) ?? opened;
    if (id != null) _open[id] = source;

    return source;
  }

  /// Opens an archive without putting it in the shared cache.
  ///
  /// Used where the caller intends to close what it opened.
  Future<OfflineTileSource?> _openUncached(OfflineMap map) async {
    if (!File(map.path).existsSync()) return null;

    try {
      return switch (map.format) {
        OfflineMapFormat.mbtiles => await MbTilesSource.open(map.path),
        OfflineMapFormat.pmtiles => await PmTilesSource.open(map.path),
        _ => null,
      };
    } catch (e) {
      // Never the path: it can carry the user's name, and this line ends up
      // in logs while debugging an import.
      debugPrint('Could not open offline map ${map.id}: $e');
      return null;
    }
  }

  Future<void> _closeSource(int id) async {
    final source = _open.remove(id);
    if (source != null) await source.close();
  }

  @override
  void dispose() {
    for (final source in _open.values) {
      unawaited(source.close());
    }
    _open.clear();
    super.dispose();
  }

  /// Never leave a partial archive behind: it would count against the user's
  /// storage and look like a real map sitting in the folder.
  Future<void> _discard(File target) async {
    if (!target.existsSync()) return;
    try {
      await target.delete();
    } catch (e) {
      debugPrint('Could not remove a partial import: $e');
    }
  }

  /// Where archives live.
  ///
  /// Application Support rather than Documents: these are the app's copies of
  /// the user's files, they can be re-imported, and they should not clutter
  /// the Files app. Tests pass their own directory to the constructor.
  Future<Directory> _storageDirectory() async {
    final override = _storageOverride;
    if (override != null) {
      if (!override.existsSync()) override.createSync(recursive: true);
      return override;
    }

    final base = await path_provider.getApplicationSupportDirectory();
    final directory = Directory(p.join(base.path, storageFolder));
    if (!directory.existsSync()) directory.createSync(recursive: true);

    return directory;
  }

  String _uniqueFileName(Directory directory, String sourcePath) {
    final base = p.basenameWithoutExtension(sourcePath);
    final extension = p.extension(sourcePath);

    var candidate = '$base$extension';
    var counter = 1;

    while (File(p.join(directory.path, candidate)).existsSync()) {
      candidate = '$base-$counter$extension';
      counter++;
    }

    return candidate;
  }

  /// Streams the archive across rather than reading it into memory.
  ///
  /// A 2 GB map read with readAsBytes would be 2 GB of RAM and an immediate
  /// termination on a phone.
  Future<void> _copy(
    File source,
    File target,
    void Function(double)? onProgress,
  ) async {
    final total = await source.length();
    var written = 0;

    final sink = target.openWrite();
    try {
      await for (final chunk in source.openRead()) {
        sink.add(chunk);
        written += chunk.length;
        if (total > 0) onProgress?.call(written / total);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
  }
}
