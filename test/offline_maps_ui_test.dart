import 'dart:io';

import 'package:car_tracker/core/offline/offline_map_format.dart';
import 'package:car_tracker/models/offline_map.dart';
import 'package:car_tracker/screens/settings/offline/import_map_sheet.dart';
import 'package:car_tracker/screens/settings/offline/offline_maps_screen.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/offline_map_service.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/offline_fixtures.dart';
import 'support/test_database.dart';

late Directory storage;
late Directory incoming;
late OfflineMapService service;
late MapSettingsService settings;

String source(String name) => p.join(incoming.path, name);

/// Runs real file and database work outside the fake-async zone.
///
/// sqflite's FFI factory blocks forever when a database is opened from inside
/// a widget test's clock, so every fixture and every import in this file is
/// built here rather than awaited inline.
Future<T> real<T>(WidgetTester tester, Future<T> Function() work) async {
  late T result;
  await tester.runAsync(() async => result = await work());
  return result;
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// Lets database work started from the UI actually finish.
///
/// A widget test's clock never advances real file or database I/O, and each
/// awaited round-trip needs both real time to run and a pump to deliver its
/// result — so one of each is not enough for a write followed by a reload.
Future<void> drainDatabase(WidgetTester tester, {int rounds = 3}) async {
  for (var i = 0; i < rounds; i++) {
    await real(
      tester,
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await settle(tester);
  }
}

Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await settle(tester);
}

/// An imported map, ready before anything is pumped.
Future<OfflineMap> given(
  WidgetTester tester,
  String file, {
  String name = 'Map',
  String format = 'png',
}) async {
  return real(tester, () async {
    await writeMbTiles(source(file), name: name, format: format);
    final map = await service.import(await service.inspect(source(file)));
    return map!;
  });
}

/// An imported vector map, ready before anything is pumped.
Future<OfflineMap> givenVector(
  WidgetTester tester,
  String file, {
  String name = 'Vector',
  List<String> layers = const ['earth', 'water', 'roads', 'places'],
}) async {
  return real(tester, () async {
    await writeVectorMbTiles(source(file), name: name, layers: layers);
    final map = await service.import(await service.inspect(source(file)));
    return map!;
  });
}

Future<void> pumpLibrary(
  WidgetTester tester, {
  double scale = 1.0,
  double width = 390,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = Size(width * 3, 1600 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: child!,
      ),
      home: OfflineMapsScreen(service: service, settings: settings),
    ),
  );

  await settle(tester);
}

/// Mounts the import sheet over a file, with the inspection already done.
///
/// Inspection is real file I/O started from initState, and a widget test's
/// clock never resumes it. It is performed here and handed in, so what the
/// test exercises is the sheet rather than the file system.
Future<void> pumpImport(
  WidgetTester tester,
  String path, {
  double scale = 1.0,
}) async {
  tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final candidate = await real(tester, () => service.inspect(path));

  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: child!,
      ),
      home: Scaffold(
        body: ImportMapSheet(
          service: service,
          path: path,
          candidate: candidate,
        ),
      ),
    ),
  );

  await settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => useIsolatedDatabase('offline_maps_ui'));

  setUp(() async {
    storage = fixtureDirectory('offline_ui_storage');
    incoming = fixtureDirectory('offline_ui_incoming');

    service = OfflineMapService.forTesting(storage: storage);
    await service.load();
    await service.deleteAll();

    settings = MapSettingsService.withStore(InMemorySettingsStore());
    await settings.load();
  });

  group('the library', () {
    testWidgets('says what to do when there is nothing yet', (tester) async {
      await pumpLibrary(tester);

      expect(find.text('No offline maps yet'), findsOneWidget);
      expect(find.text('Import Map'), findsOneWidget);

      // The reassurance that matters most: an empty library is not a broken
      // app, and recording never depended on this.
      expect(find.textContaining('Recording works offline'), findsOneWidget);
    });

    testWidgets('shows storage used', (tester) async {
      await pumpLibrary(tester);

      expect(find.text('Storage Used'), findsOneWidget);
      expect(find.text('0 MB'), findsOneWidget);
    });

    testWidgets('lists an imported map with its facts', (tester) async {
      await given(tester, 'dubai.mbtiles', name: 'Dubai');
      await pumpLibrary(tester);

      // SettingsSection upper-cases its headings.
      expect(find.text('Imported'), findsOneWidget);
      expect(find.text('Dubai'), findsOneWidget);

      // Everything needed to judge the map without opening it: what it is,
      // what it costs, how far in it goes, and roughly where it is.
      expect(
        find.text(
          'MBTiles · Raster · 12 KB · Zoom 8–12 · Around 25.1°N, '
          '55.3°E',
        ),
        findsOneWidget,
      );
      expect(find.text('Available Offline'), findsOneWidget);
    });

    testWidgets('a broken map says so instead of claiming to work', (
      tester,
    ) async {
      final map = await given(tester, 'gone.mbtiles', name: 'Gone');
      await real(tester, () async {
        await File(map.path).delete();
        await service.verifyAll();
      });

      await pumpLibrary(tester);

      expect(find.textContaining('no longer available'), findsOneWidget);
      expect(find.text('Available Offline'), findsNothing);
    });

    testWidgets('tapping a map opens its details and actions', (tester) async {
      await given(tester, 'oman.mbtiles', name: 'Oman');
      await pumpLibrary(tester);

      await tapAndSettle(tester, find.text('Oman'));

      expect(find.text('Use This Map'), findsOneWidget);
      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      expect(find.text('Coverage'), findsOneWidget);
      expect(find.text('Zoom'), findsOneWidget);
    });

    testWidgets('choosing a map pins it for the resolver', (tester) async {
      final map = await given(tester, 'pick.mbtiles', name: 'Pick');
      await pumpLibrary(tester);

      await tapAndSettle(tester, find.text('Pick'));
      await tapAndSettle(tester, find.text('Use This Map'));

      expect(settings.preferredOfflineMapId, map.id);
    });

    testWidgets('and the choice can be handed back to Automatic', (
      tester,
    ) async {
      final map = await given(tester, 'pin.mbtiles', name: 'Pinned');
      await pumpLibrary(tester);

      await tapAndSettle(tester, find.text('Pinned'));
      await tapAndSettle(tester, find.text('Use This Map'));
      expect(settings.preferredOfflineMapId, map.id);

      // Without this row, a user who pinned a map of Dubai would find no map
      // at all on a drive to Salalah and nothing obvious to undo — a pinned
      // map is deliberately never swapped for another.
      await tapAndSettle(tester, find.text('Choose Automatically'));
      expect(settings.preferredOfflineMapId, isNull);
    });

    testWidgets('a delete that fails does not claim the space back', (
      tester,
    ) async {
      final map = await given(tester, 'stuck.mbtiles', name: 'Stuck');
      await pumpLibrary(tester);

      await real(tester, () async {
        Process.runSync('chmod', ['500', storage.path]);
      });
      addTearDown(() => Process.runSync('chmod', ['700', storage.path]));

      await tapAndSettle(tester, find.text('Stuck'));
      await tapAndSettle(tester, find.text('Delete'));
      await tapAndSettle(tester, find.widgetWithText(TextButton, 'Delete'));

      // The deletion itself is real file I/O, which a widget test's clock
      // never advances; the pause lets it actually fail.
      await real(tester, () => Future<void>.delayed(Duration.zero));
      await settle(tester);

      // Still listed, still on disk, and the user is told rather than shown a
      // library that quietly disagrees with their storage screen.
      expect(service.maps, hasLength(1));
      expect(File(map.path).existsSync(), isTrue);
      expect(find.textContaining('could not be removed'), findsOneWidget);
    });

    testWidgets('a vector map says so, with its schema and style', (
      tester,
    ) async {
      await givenVector(tester, 'city.mbtiles', name: 'City');
      await pumpLibrary(tester);

      expect(
        find.textContaining('MBTiles · Vector'),
        findsOneWidget,
        reason:
            'raster and vector fail in different ways and must be told '
            'apart at a glance',
      );
      expect(find.textContaining('Available Offline · Light'), findsOneWidget);
    });

    testWidgets('a vector map with an unknown schema asks for a style', (
      tester,
    ) async {
      await givenVector(
        tester,
        'odd.mbtiles',
        name: 'Odd',
        layers: const ['my_roads', 'my_rivers'],
      );
      await pumpLibrary(tester);

      // Imported, listed, and honest: not "ready", not "damaged".
      expect(find.text('Needs a style before it can be drawn'), findsOneWidget);
    });

    testWidgets('the style picker offers only compatible styles', (
      tester,
    ) async {
      await givenVector(tester, 'styled.mbtiles', name: 'Styled');
      await pumpLibrary(tester);

      await tapAndSettle(tester, find.text('Styled'));
      await tapAndSettle(tester, find.text('Map Style'));

      // Protomaps geometry, so the Protomaps styles and nothing else. An
      // OpenMapTiles style here would draw an empty map with no error.
      expect(find.text('Map Style'), findsOneWidget);
      expect(find.text('Light'), findsOneWidget);
      expect(find.text('Dark'), findsOneWidget);
      expect(find.textContaining('OpenMapTiles'), findsNothing);
      expect(find.text('Use my own style…'), findsOneWidget);
    });

    testWidgets('choosing a style records it against that map', (tester) async {
      final map = await givenVector(tester, 'pick.mbtiles', name: 'Pick');
      await pumpLibrary(tester);

      await tapAndSettle(tester, find.text('Pick'));
      await tapAndSettle(tester, find.text('Map Style'));
      await tapAndSettle(tester, find.text('Dark'));

      // Two round-trips of real database work — the write, then the reload —
      // each of which needs real time to run and a pump to deliver.
      await drainDatabase(tester);

      final updated = service.maps.firstWhere((m) => m.id == map.id);
      expect(updated.styleId, 'protomaps-dark');
      expect(updated.style!.surface.name, 'dark');
    });

    testWidgets('a raster map is offered no style control at all', (
      tester,
    ) async {
      await given(tester, 'raster.mbtiles', name: 'Raster');
      await pumpLibrary(tester);

      await tapAndSettle(tester, find.text('Raster'));

      // A raster archive carries its own appearance; a style row against one
      // would be a control that does nothing.
      expect(find.text('Map Style'), findsNothing);
      expect(find.text('Raster tiles'), findsOneWidget);
    });

    testWidgets('deleting asks first', (tester) async {
      await given(tester, 'd.mbtiles', name: 'Doomed');
      await pumpLibrary(tester);

      await tapAndSettle(tester, find.text('Doomed'));
      await tapAndSettle(tester, find.text('Delete'));

      // Destructive and irreversible, so it is confirmed rather than done.
      expect(find.text('Delete Doomed?'), findsOneWidget);

      await tapAndSettle(tester, find.text('Cancel'));
      expect(service.maps, hasLength(1));
    });

    for (final scale in [1.3, 2.0]) {
      testWidgets('no overflow at ${scale}x on a narrow phone', (tester) async {
        await given(tester, 's.mbtiles', name: 'Scaled');
        await pumpLibrary(tester, scale: scale, width: 320);

        expect(tester.takeException(), isNull);
        expect(find.text('Scaled'), findsOneWidget);
      });
    }

    testWidgets('renders in dark mode', (tester) async {
      await pumpLibrary(tester, brightness: Brightness.dark);

      expect(tester.takeException(), isNull);
      expect(find.text('Offline Maps'), findsOneWidget);
    });
  });

  group('the import flow', () {
    testWidgets('describes a supported archive before copying it', (
      tester,
    ) async {
      await real(
        tester,
        () => writeMbTiles(source('dubai.mbtiles'), name: 'Dubai'),
      );

      await pumpImport(tester, source('dubai.mbtiles'));

      expect(find.text('Dubai'), findsOneWidget);
      expect(find.text('MBTiles'), findsOneWidget);
      expect(find.text('Offline Basemap'), findsOneWidget);
      expect(find.text('Supported'), findsOneWidget);
      expect(find.text('Add Map'), findsOneWidget);

      // Nothing copied yet — the whole point of inspecting first.
      expect(storage.listSync(), isEmpty);
    });

    testWidgets('a Garmin map is named and refused, not silently added', (
      tester,
    ) async {
      final bytes = List<int>.filled(512, 0);
      bytes.setRange(0x10, 0x16, 'DSKIMG'.codeUnits);
      await real(
        tester,
        () => File(source('gmapsupp.img')).writeAsBytes(bytes),
      );

      await pumpImport(tester, source('gmapsupp.img'));

      expect(find.text(OfflineMapFormat.garminImg.label), findsOneWidget);
      expect(find.text('Not supported'), findsOneWidget);
      expect(find.textContaining('proprietary vector format'), findsOneWidget);

      // No way to add it, and nothing copied.
      expect(find.text('Add Map'), findsNothing);
      expect(storage.listSync(), isEmpty);
    });

    testWidgets('a vector archive is offered with its schema and style', (
      tester,
    ) async {
      // Inverted deliberately: this used to assert that a vector archive was
      // named and refused, which was the honest answer when the app had no
      // vector renderer.
      await real(tester, () => writeVectorMbTiles(source('vector.mbtiles')));

      await pumpImport(tester, source('vector.mbtiles'));

      expect(find.text('Supported'), findsOneWidget);
      expect(find.text('Vector'), findsOneWidget);
      expect(find.text('Protomaps'), findsOneWidget);
      expect(find.textContaining('damaged'), findsNothing);
    });

    testWidgets('a vector archive with an unknown schema says it needs a '
        'style', (tester) async {
      await real(
        tester,
        () => writeVectorMbTiles(
          source('odd.mbtiles'),
          layers: const ['my_roads', 'my_rivers'],
        ),
      );

      await pumpImport(tester, source('odd.mbtiles'));

      // Importable, and honest about what it will and will not do yet.
      expect(find.text('Custom schema'), findsOneWidget);
      expect(find.textContaining('style'), findsWidgets);
    });

    testWidgets('a GPX is called a track, not a basemap', (tester) async {
      await real(
        tester,
        () => File(source('ride.gpx')).writeAsString('<gpx version="1.1"/>'),
      );

      await pumpImport(tester, source('ride.gpx'));

      expect(find.text('GPX'), findsOneWidget);
      expect(find.text('Overlay'), findsOneWidget);
      expect(find.text('Offline Basemap'), findsNothing);
    });

    testWidgets('a damaged archive is reported as damaged', (tester) async {
      await real(
        tester,
        () => File(source('broken.mbtiles')).writeAsBytes([
          ...'SQLite format 3'.codeUnits,
          0,
          ...List<int>.filled(64, 0),
        ]),
      );

      await pumpImport(tester, source('broken.mbtiles'));

      expect(find.text('Not supported'), findsOneWidget);
      expect(find.textContaining('damaged'), findsOneWidget);
    });

    for (final scale in [1.3, 2.0]) {
      testWidgets('the sheet does not overflow at ${scale}x', (tester) async {
        await real(
          tester,
          () => writeMbTiles(source('s.mbtiles'), name: 'Scaled'),
        );

        await pumpImport(tester, source('s.mbtiles'), scale: scale);

        expect(tester.takeException(), isNull);
        expect(find.text('Supported'), findsOneWidget);
      });
    }
  });
}
