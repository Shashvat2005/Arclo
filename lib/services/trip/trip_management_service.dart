import 'dart:ui' show Rect;

import 'package:car_tracker/core/location/route_view.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/database/dao/collection_dao.dart';
import 'package:car_tracker/database/dao/trip_dao.dart';
import 'package:car_tracker/models/collection.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/repository/collection_repository.dart';
import 'package:car_tracker/repository/trip_repository.dart';
import 'package:car_tracker/services/export/export_service.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:share_plus/share_plus.dart';

/// Metadata operations on a completed trip: name, favourite, notes,
/// collections, and single-trip export.
///
/// Deliberately separate from [TripService], which owns recording. Nothing here
/// touches route points or statistics, so callers never need to re-run
/// TripAnalyzer after one of these operations.
class TripManagementService {
  TripManagementService._();

  static final TripManagementService instance = TripManagementService._();

  final TripRepository _tripRepository = TripRepository(TripDao());
  final CollectionRepository _collectionRepository = CollectionRepository(
    CollectionDao(),
  );

  /// Longest note accepted, to keep a runaway paste out of the database.
  static const int maxNotesLength = 2000;

  // ───────────────────────────────────────────────────────────────
  // Trip metadata
  // ───────────────────────────────────────────────────────────────

  /// Renames a trip. Returns the updated trip, or null when [name] is blank or
  /// the trip is unknown.
  ///
  /// The returned trip carries the same statistics, so the caller can update
  /// its state without reloading the route.
  Future<Trip?> rename(Trip trip, String name) async {
    final cleaned = normalizeName(name);
    if (cleaned == null || trip.id == null) return null;

    final updated = trip.copyWith(name: cleaned);
    final saved = await _tripRepository.updateTrip(updated);

    return saved ? updated : null;
  }

  /// Sets the favourite flag and returns the updated trip.
  Future<Trip?> setFavorite(Trip trip, bool isFavorite) async {
    if (trip.id == null) return null;

    final updated = trip.copyWith(isFavorite: isFavorite);
    final saved = await _tripRepository.updateTrip(updated);

    return saved ? updated : null;
  }

  /// Saves a note. Passing blank text clears it.
  Future<Trip?> setNotes(Trip trip, String? notes) async {
    if (trip.id == null) return null;

    final cleaned = normalizeNotes(notes);
    final updated = cleaned == null
        ? trip.copyWith(clearNotes: true)
        : trip.copyWith(notes: cleaned);

    final saved = await _tripRepository.updateTrip(updated);

    return saved ? updated : null;
  }

  /// Trims a trip name and rejects blanks. Trips are never left unnamed by the
  /// user here; the recording flow is what may create an empty name.
  static String? normalizeName(String raw) {
    final cleaned = raw.trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  /// Trims a note, collapses a whitespace-only note to null, and caps length.
  /// Interior line breaks are preserved.
  static String? normalizeNotes(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return null;
    return cleaned.length > maxNotesLength
        ? cleaned.substring(0, maxNotesLength)
        : cleaned;
  }

  // ───────────────────────────────────────────────────────────────
  // Collections
  // ───────────────────────────────────────────────────────────────

  Future<List<Collection>> getCollections() =>
      _collectionRepository.getAllCollections();

  Future<int?> createCollection(String name) =>
      _collectionRepository.createCollection(name);

  Future<bool> renameCollection(int id, String name) =>
      _collectionRepository.renameCollection(id, name);

  Future<bool> deleteCollection(int id) =>
      _collectionRepository.deleteCollection(id);

  Future<List<Trip>> getTripsInCollection(int collectionId) =>
      _collectionRepository.getTripsInCollection(collectionId);

  Future<List<int>> getCollectionIdsForTrip(int tripId) =>
      _collectionRepository.getCollectionIdsForTrip(tripId);

  Future<void> setCollectionsForTrip({
    required int tripId,
    required Set<int> collectionIds,
  }) => _collectionRepository.setCollectionsForTrip(
    tripId: tripId,
    collectionIds: collectionIds,
  );

  // ───────────────────────────────────────────────────────────────
  // Export
  // ───────────────────────────────────────────────────────────────

  /// Exports one trip as JSON and GPX.
  ///
  /// Reuses [ExportService.exportTrip], the same writer the recording flow
  /// already uses, so there is only one export implementation. The Settings
  /// "export all trips" path is untouched.
  Future<ExportResult> exportTrip(Trip trip) async {
    final tripId = trip.id;
    if (tripId == null) {
      throw StateError('Cannot export a trip that has not been saved.');
    }

    final points = await TripService.instance.getRoute(tripId);
    if (points.isEmpty) {
      throw StateError('This trip has no recorded points to export.');
    }

    return ExportService.instance.exportTrip(
      tripName: trip.name.trim().isNotEmpty ? trip.name.trim() : 'Trip $tripId',
      points: trip.savedRoute == RouteView.filtered ? points.onRoute : points,
      backupJson: await TripService.instance.exportTripJson(trip, points),
    );
  }

  /// Writes one trip in the chosen [formats] and returns the files.
  ///
  /// Shared by both the Share and Save flows so a single trip is only ever
  /// serialised one way.
  Future<List<XFile>> buildExportFiles(
    Trip trip,
    Set<TripExportFormat> formats,
  ) async {
    final tripId = trip.id;
    if (tripId == null) {
      throw StateError('Cannot export a trip that has not been saved.');
    }
    if (formats.isEmpty) {
      throw StateError('Choose at least one format.');
    }

    final points = await TripService.instance.getRoute(tripId);
    if (points.isEmpty) {
      throw StateError('This trip has no recorded points to export.');
    }

    final files = await ExportService.instance.exportTripFiles(
      tripName: displayName(trip),
      points: trip.savedRoute == RouteView.filtered ? points.onRoute : points,
      formats: formats,
      backupJson: formats.contains(TripExportFormat.json)
          ? await TripService.instance.exportTripJson(trip, points)
          : null,
    );

    return files.map((file) => XFile(file.path)).toList();
  }

  /// Hands the trip's files to the system share sheet.
  ///
  /// The same sheet backs Save: on iOS its "Save to Files" action is the
  /// native way to write to the device, and it accepts several files in one
  /// operation, so "All" stays a single user gesture.
  Future<ShareResult> shareTripFiles(
    Trip trip,
    Set<TripExportFormat> formats, {
    String? subject,
    Rect? sharePositionOrigin,
  }) async {
    final files = await buildExportFiles(trip, formats);

    return SharePlus.instance.share(
      ShareParams(
        files: files,
        subject: subject ?? displayName(trip),
        // Required for the iPad popover anchor; ignored on iPhone.
        sharePositionOrigin: sharePositionOrigin,
      ),
    );
  }

  /// Trip name for filenames and share subjects, with a stable fallback.
  static String displayName(Trip trip) {
    final name = trip.name.trim();
    return name.isNotEmpty ? name : 'Trip ${trip.id ?? ''}'.trim();
  }
}
