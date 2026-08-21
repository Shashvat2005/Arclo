import 'dart:io';

import 'package:car_tracker/core/offline/geo_bounds.dart';
import 'package:car_tracker/core/offline/map_file_inspector.dart';
import 'package:car_tracker/core/offline/offline_map_format.dart';
import 'package:car_tracker/core/offline/offline_map_selection.dart';
import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:car_tracker/models/offline_map.dart';
import 'package:car_tracker/services/offline_map_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;

import 'support/offline_fixtures.dart';
import 'support/test_database.dart';

late Directory incoming;
late Directory storage;
late OfflineMapService service;

String source(String name) => p.join(incoming.path, name);

/// A registered map, for the pure selection tests.
OfflineMap mapOf({
  int? id,
  String name = 'Map',
  GeoBounds? bounds,
  int? minZoom = 8,
  int? maxZoom = 14,
  OfflineMapStatus status = OfflineMapStatus.ready,
  DateTime? createdAt,
}) {
  return OfflineMap(
    id: id,
    name: name,
    format: OfflineMapFormat.mbtiles,
    origin: OfflineMapOrigin.imported,
    path: '/tmp/$name.mbtiles',
    sizeBytes: 1024,
    createdAt: createdAt ?? DateTime(2026, 1, 1),
    bounds: bounds,
    minZoom: minZoom,
    maxZoom: maxZoom,
    status: status,
  );
}

const dubai = GeoBounds(west: 55.0, south: 24.8, east: 55.6, north: 25.4);
const uae = GeoBounds(west: 51.5, south: 22.6, east: 56.4, north: 26.1);
final inDubai = LatLng(25.2, 55.3);
final inSalalah = LatLng(17.0, 54.1);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => useIsolatedDatabase('offline_map_service'));

  setUp(() async {
    incoming = fixtureDirectory('offline_service_incoming');
    storage = fixtureDirectory('offline_service_storage');

    service = OfflineMapService.forTesting(storage: storage);
    await service.load();
    // A shared database across tests in this file; start each one clean.
    await service.deleteAll();
  });

  group('inspecting a chosen file', () {
    test('a good MBTiles archive is importable', () async {
      await writeMbTiles(source('dubai.mbtiles'), name: 'Dubai');

      final candidate = await service.inspect(source('dubai.mbtiles'));

      expect(candidate.canImport, isTrue);
      expect(candidate.suggestedName, 'Dubai');
      expect(candidate.report.format, OfflineMapFormat.mbtiles);
    });

    test('a Garmin IMG is named, not dismissed', () async {
      // The distinction the whole inspection step exists for: the file is
      // fine and correctly identified, and the app is the limitation.
      final bytes = List<int>.filled(512, 0);
      bytes.setRange(0x10, 0x16, 'DSKIMG'.codeUnits);
      await File(source('gmapsupp.img')).writeAsBytes(bytes);

      final candidate = await service.inspect(source('gmapsupp.img'));

      expect(candidate.report.format, OfflineMapFormat.garminImg);
      expect(
        candidate.report.renderability,
        Renderability.recognisedNotSupported,
      );
      expect(candidate.canImport, isFalse);
      expect(candidate.report.detail, contains('Garmin'));
    });

    test('a GPX is classified as an overlay, not a basemap', () async {
      await File(source('ride.gpx')).writeAsString('<gpx version="1.1"/>');

      final candidate = await service.inspect(source('ride.gpx'));

      expect(candidate.report.format, OfflineMapFormat.gpx);
      expect(candidate.report.kind, OfflineMapKind.overlay);
      expect(candidate.canImport, isFalse);
    });

    test('nonsense is refused as not a map', () async {
      await File(source('notes.txt')).writeAsBytes([1, 2, 3, 4, 5]);

      final candidate = await service.inspect(source('notes.txt'));

      expect(candidate.report.problem, MapProblem.notAMap);
    });

    test('a file that is not there is refused, not a crash', () async {
      final candidate = await service.inspect(source('ghost.mbtiles'));

      expect(candidate.canImport, isFalse);
      expect(candidate.report.problem, MapProblem.unreadable);
    });
  });

  group('importing', () {
    test('copies the archive and registers it', () async {
      await writeMbTiles(source('dubai.mbtiles'), name: 'Dubai');
      final candidate = await service.inspect(source('dubai.mbtiles'));

      final map = await service.import(candidate);

      expect(map, isNotNull);
      expect(map!.name, 'Dubai');
      expect(File(map.path).existsSync(), isTrue);
      expect(p.isWithin(storage.path, map.path), isTrue);
      expect(service.maps, hasLength(1));
    });

    test('reports progress while copying', () async {
      await writeMbTiles(source('big.mbtiles'));
      final candidate = await service.inspect(source('big.mbtiles'));

      final progress = <double>[];
      await service.import(candidate, onProgress: progress.add);

      expect(progress, isNotEmpty);
      expect(progress.last, closeTo(1.0, 1e-9));
    });

    test('the original file is left alone', () async {
      await writeMbTiles(source('mine.mbtiles'));
      final candidate = await service.inspect(source('mine.mbtiles'));

      await service.import(candidate);

      // The user's copy in Files is theirs; the app takes a copy and does not
      // move or delete the original.
      expect(File(source('mine.mbtiles')).existsSync(), isTrue);
    });

    test('two files with the same name do not overwrite each other', () async {
      await writeMbTiles(source('map.mbtiles'), name: 'First');
      final first = await service.import(
        await service.inspect(source('map.mbtiles')),
      );

      await writeMbTiles(source('map.mbtiles'), name: 'Second');
      final second = await service.import(
        await service.inspect(source('map.mbtiles')),
      );

      expect(first!.path, isNot(second!.path));
      expect(File(first.path).existsSync(), isTrue);
      expect(File(second.path).existsSync(), isTrue);
    });

    test('an unsupported file is never imported', () async {
      await File(source('junk.bin')).writeAsBytes([9, 9, 9]);

      final map = await service.import(
        await service.inspect(source('junk.bin')),
      );

      expect(map, isNull);
      expect(service.maps, isEmpty);
      // And nothing was copied, so no storage was spent finding out.
      expect(storage.listSync(), isEmpty);
    });

    test('the imported archive really is readable afterwards', () async {
      await writeMbTiles(source('t.mbtiles'), tiles: [(8, 100, 60)]);
      final map = await service.import(
        await service.inspect(source('t.mbtiles')),
      );

      final opened = await service.openSource(map!);

      expect(opened, isNotNull);
      expect(await opened!.tile(8, 100, 60), tileBytes(8, 100, 60));
    });
  });

  group('storage management', () {
    test('adds up what the maps occupy', () async {
      await writeMbTiles(source('a.mbtiles'));
      await writeMbTiles(source('b.mbtiles'));

      await service.import(await service.inspect(source('a.mbtiles')));
      await service.import(await service.inspect(source('b.mbtiles')));

      expect(service.maps, hasLength(2));
      expect(service.totalBytes, greaterThan(0));
      expect(service.totalSizeLabel, isNotEmpty);
    });

    test('deleting removes the row and frees the file', () async {
      await writeMbTiles(source('gone.mbtiles'));
      final map = await service.import(
        await service.inspect(source('gone.mbtiles')),
      );
      final path = map!.path;

      await service.delete(map.id!);

      expect(service.maps, isEmpty);
      expect(
        File(path).existsSync(),
        isFalse,
        reason: 'the file would be storage the user cannot see or reclaim',
      );
    });

    test('deleting everything leaves nothing behind', () async {
      await writeMbTiles(source('a.mbtiles'));
      await writeMbTiles(source('b.mbtiles'));
      await service.import(await service.inspect(source('a.mbtiles')));
      await service.import(await service.inspect(source('b.mbtiles')));

      await service.deleteAll();

      expect(service.maps, isEmpty);
      expect(storage.listSync(), isEmpty);
      expect(service.totalBytes, 0);
    });

    test('a map whose file vanished is reported missing, not ready', () async {
      await writeMbTiles(source('vanishing.mbtiles'));
      final map = await service.import(
        await service.inspect(source('vanishing.mbtiles')),
      );

      // Moved, deleted, or on a volume that unmounted.
      await File(map!.path).delete();
      await service.verifyAll();

      final checked = service.maps.single;
      expect(checked.status, OfflineMapStatus.missing);
      expect(checked.isUsable, isFalse);
      expect(checked.status.message, contains('no longer available'));
    });

    test('a map that became unreadable is reported damaged', () async {
      await writeMbTiles(source('rot.mbtiles'));
      final map = await service.import(
        await service.inspect(source('rot.mbtiles')),
      );

      await File(map!.path).writeAsBytes([0, 1, 2, 3, 4, 5, 6, 7]);
      await service.verifyAll();

      expect(service.maps.single.status, OfflineMapStatus.damaged);
    });

    test('orphaned files from a failed import are cleaned up', () async {
      // What an import interrupted between the copy and the insert leaves:
      // invisible in the UI and potentially gigabytes.
      await File(p.join(storage.path, 'orphan.mbtiles')).writeAsBytes([1, 2]);

      final removed = await service.cleanUpOrphans();

      expect(removed, 1);
      expect(storage.listSync(), isEmpty);
    });

    test('cleanup never touches a registered map', () async {
      await writeMbTiles(source('keep.mbtiles'));
      final map = await service.import(
        await service.inspect(source('keep.mbtiles')),
      );

      final removed = await service.cleanUpOrphans();

      expect(removed, 0);
      expect(File(map!.path).existsSync(), isTrue);
    });

    test('renaming changes the name and nothing else', () async {
      await writeMbTiles(source('r.mbtiles'), name: 'Original');
      final map = await service.import(
        await service.inspect(source('r.mbtiles')),
      );

      await service.rename(map!.id!, 'My Map');

      final renamed = service.maps.single;
      expect(renamed.name, 'My Map');
      expect(renamed.path, map.path);
      expect(renamed.sizeBytes, map.sizeBytes);
    });
  });

  group('deletion tells the truth about storage', () {
    test('a file that cannot be removed keeps its registration', () async {
      await writeMbTiles(source('stuck.mbtiles'));
      final map = await service.import(
        await service.inspect(source('stuck.mbtiles')),
      );

      // A read-only directory is the ordinary version of this: a volume
      // mounted read-only, a container the OS has locked. The archive is
      // still there afterwards either way.
      Process.runSync('chmod', ['500', storage.path]);
      addTearDown(() => Process.runSync('chmod', ['700', storage.path]));

      await expectLater(
        service.delete(map!.id!),
        throwsA(
          isA<OfflineMapException>().having(
            (e) => e.problem,
            'problem',
            MapProblem.deleteFailed,
          ),
        ),
      );

      // The row survives, because the gigabytes did. Dropping it would report
      // the space as freed while leaving a file nothing in the app can find
      // again — storage the user could only reclaim by reinstalling.
      expect(service.maps, hasLength(1));
      expect(File(map.path).existsSync(), isTrue);
      expect(service.totalBytes, greaterThan(0));
    });

    test('a map whose file vanished stops counting against storage', () async {
      await writeMbTiles(source('ghost.mbtiles'));
      final map = await service.import(
        await service.inspect(source('ghost.mbtiles')),
      );

      expect(service.totalBytes, greaterThan(0));

      await File(map!.path).delete();
      await service.verifyAll();

      // Those bytes are already free. Still reporting them sends the user
      // hunting for space they have.
      expect(service.maps.single.status, OfflineMapStatus.missing);
      expect(service.totalBytes, 0);
    });

    test('a file already gone still deletes cleanly', () async {
      await writeMbTiles(source('vanished.mbtiles'));
      final map = await service.import(
        await service.inspect(source('vanished.mbtiles')),
      );

      await File(map!.path).delete();

      // Nothing left to free, so there is nothing to report and the
      // registration should go.
      await service.delete(map.id!);
      expect(service.maps, isEmpty);
    });

    test('deleting many reports how many resisted', () async {
      await writeMbTiles(source('a.mbtiles'));
      await writeMbTiles(source('b.mbtiles'));
      await service.import(await service.inspect(source('a.mbtiles')));
      await service.import(await service.inspect(source('b.mbtiles')));

      Process.runSync('chmod', ['500', storage.path]);
      addTearDown(() => Process.runSync('chmod', ['700', storage.path]));

      expect(await service.deleteAllReportingFailures(), 2);
      expect(service.maps, hasLength(2));
    });
  });

  group('verification does not disturb a map being drawn', () {
    test('an open archive keeps serving tiles afterwards', () async {
      await writeMbTiles(source('live.mbtiles'), tiles: const [(8, 100, 60)]);
      final map = await service.import(
        await service.inspect(source('live.mbtiles')),
      );

      // What the tile layer holds while the user is looking at the map.
      final open = await service.openSource(map!);
      expect(await open!.tile(8, 100, 60), isNotNull);

      await service.verifyAll();

      // Verification used to open the archive through the shared cache and
      // then close it, leaving a closed handle behind: every tile after the
      // first Settings visit came back blank, with the map still insisting it
      // was Available Offline.
      final after = await service.openSource(service.maps.single);
      expect(await after!.tile(8, 100, 60), isNotNull);
      expect(service.maps.single.status, OfflineMapStatus.ready);
    });
  });

  group('importing the same archive twice', () {
    test('both copies are kept and neither is clobbered', () async {
      await writeMbTiles(source('twice.mbtiles'), name: 'Twice');

      final first = await service.import(
        await service.inspect(source('twice.mbtiles')),
      );
      final second = await service.import(
        await service.inspect(source('twice.mbtiles')),
        name: 'Twice again',
      );

      expect(first!.path, isNot(second!.path));
      expect(File(first.path).existsSync(), isTrue);
      expect(File(second.path).existsSync(), isTrue);

      // Deleting one leaves the other readable, which is the thing a shared
      // filename would have broken.
      await service.delete(first.id!);
      expect(File(second.path).existsSync(), isTrue);
      expect(await service.openSource(service.maps.single), isNotNull);
    });

    test('renaming leaves the identifier and the file alone', () async {
      await writeMbTiles(source('rename.mbtiles'));
      final map = await service.import(
        await service.inspect(source('rename.mbtiles')),
      );

      await service.rename(map!.id!, 'My Map');
      final renamed = service.maps.single;

      expect(renamed.id, map.id);
      expect(renamed.path, map.path);
      expect(renamed.name, 'My Map');
      expect(File(map.path).existsSync(), isTrue);
    });

    test('a blank name is refused rather than stored', () async {
      await writeMbTiles(source('blank.mbtiles'), name: 'Keep');
      final map = await service.import(
        await service.inspect(source('blank.mbtiles')),
      );

      await service.rename(map!.id!, '   ');
      expect(service.maps.single.name, 'Keep');
    });
  });

  group('coverage', () {
    test('a point inside the bounds is covered', () {
      expect(mapOf(bounds: dubai).coversLocation(inDubai), isTrue);
    });

    test('a point outside is not', () {
      // The failure this exists to prevent: a map of Dubai drawn over a drive
      // in Salalah, with blank tiles and no explanation.
      expect(mapOf(bounds: dubai).coversLocation(inSalalah), isFalse);
    });

    test('the boundary counts as inside', () {
      final corner = LatLng(dubai.south, dubai.west);
      expect(mapOf(bounds: dubai).coversLocation(corner), isTrue);
    });

    test('an archive that declares nothing is given the benefit of doubt', () {
      // It may well be a world map, and refusing to try leaves the user with
      // no map at all.
      expect(mapOf(bounds: null).coversLocation(inSalalah), isTrue);
    });

    test('zoom coverage is honoured', () {
      final map = mapOf(minZoom: 8, maxZoom: 12);

      expect(map.coversZoom(8), isTrue);
      expect(map.coversZoom(12), isTrue);
      expect(map.coversZoom(7), isFalse);
      expect(map.coversZoom(13), isFalse);
    });
  });

  group('choosing between overlapping maps', () {
    test('nothing covering here means nothing is drawn', () {
      final chosen = OfflineMapSelection.choose(
        maps: [mapOf(id: 1, bounds: dubai)],
        location: inSalalah,
      );

      expect(chosen, isNull);
    });

    test('the more specific map wins', () {
      // A city map and a country map both cover the city; the city map is
      // almost always the more detailed one.
      final chosen = OfflineMapSelection.choose(
        maps: [
          mapOf(id: 1, name: 'UAE', bounds: uae),
          mapOf(id: 2, name: 'Dubai', bounds: dubai),
        ],
        location: inDubai,
      );

      expect(chosen!.name, 'Dubai');
    });

    test('a map that reaches this zoom beats one that does not', () {
      final chosen = OfflineMapSelection.choose(
        maps: [
          mapOf(id: 1, name: 'Detailed city', bounds: dubai, maxZoom: 8),
          mapOf(id: 2, name: 'Country', bounds: uae, maxZoom: 16),
        ],
        location: inDubai,
        zoom: 15,
      );

      expect(chosen!.name, 'Country');
    });

    test('the choice never depends on list order', () {
      final maps = [
        mapOf(id: 1, name: 'A', bounds: uae),
        mapOf(id: 2, name: 'B', bounds: dubai),
        mapOf(id: 3, name: 'C', bounds: dubai),
      ];

      final forward = OfflineMapSelection.choose(maps: maps, location: inDubai);
      final reversed = OfflineMapSelection.choose(
        maps: maps.reversed.toList(),
        location: inDubai,
      );

      // A map that swaps itself out as the user pans reads as a bug even when
      // both maps are correct.
      expect(forward!.id, reversed!.id);
    });

    test('identical candidates fall back to the most recent', () {
      final chosen = OfflineMapSelection.choose(
        maps: [
          mapOf(
            id: 1,
            name: 'Old',
            bounds: dubai,
            createdAt: DateTime(2026, 1),
          ),
          mapOf(
            id: 2,
            name: 'New',
            bounds: dubai,
            createdAt: DateTime(2026, 6),
          ),
        ],
        location: inDubai,
      );

      expect(chosen!.name, 'New');
    });

    test('the user’s choice outranks everything', () {
      final chosen = OfflineMapSelection.choose(
        maps: [
          mapOf(id: 1, name: 'Dubai', bounds: dubai),
          mapOf(id: 2, name: 'UAE', bounds: uae),
        ],
        location: inDubai,
        preferredId: 2,
      );

      expect(chosen!.name, 'UAE');
    });

    test('and a pinned map that misses is nothing, not a substitute', () {
      // Silently swapping in a different map is how a user ends up looking at
      // the wrong country and trusting it.
      final chosen = OfflineMapSelection.choose(
        maps: [
          mapOf(id: 1, name: 'Dubai', bounds: dubai),
          mapOf(id: 2, name: 'UAE', bounds: uae),
        ],
        location: inSalalah,
        preferredId: 2,
      );

      expect(chosen, isNull);
    });

    test('a broken map is never chosen', () {
      final chosen = OfflineMapSelection.choose(
        maps: [
          mapOf(id: 1, bounds: dubai, status: OfflineMapStatus.missing),
          mapOf(id: 2, bounds: dubai, status: OfflineMapStatus.damaged),
        ],
        location: inDubai,
      );

      expect(chosen, isNull);
    });
  });
}
