import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:car_tracker/database/dao/location_point_dao.dart';
import 'package:car_tracker/database/dao/stop_dao.dart';
import 'package:car_tracker/database/dao/trip_dao.dart';
import 'package:car_tracker/database/dao/vehicle_dao.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/recorded_stop.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/core/location/route_view.dart';
import 'package:car_tracker/providers/theme_provider.dart';
import 'package:car_tracker/screens/settings/settings_screen.dart';
import 'package:car_tracker/screens/trip_history/trip_history_screen.dart';
import 'package:car_tracker/services/export/gpx_exporter.dart';
import 'package:car_tracker/services/export/json_exporter.dart';
import 'package:car_tracker/services/export/trip_csv_columns.dart';
import 'package:car_tracker/services/import/trip_import_service.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:car_tracker/services/trip/trip_analyzer.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'support/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final importer = TripImportService.instance;
  final trips = TripDao();
  final start = DateTime.utc(2026, 10, 1, 9);

  setUpAll(() async {
    await useIsolatedDatabase('trip_import');
    await MapSettingsService.instance.load();
    await TrackingSettingsService.instance.loadStopThreshold();
    await TrackingSettingsService.instance.loadAccuracyMode();
    await TrackingSettingsService.instance.loadFilterSettings();
  });
  setUp(trips.deleteAll);

  LocationPoint fix(int second, {int filtered = 0}) => LocationPoint(
    id: 900 + second,
    tripId: 800,
    latitude: 28.6 + second / 100000,
    longitude: 77.2,
    altitude: 25,
    speed: filtered == 0 ? 4 : -1,
    bearing: 15,
    accuracy: 5,
    verticalAccuracy: 2,
    timestamp: start.add(Duration(seconds: second)),
    isFiltered: filtered,
  );

  TripImportFile file(String name, String contents) =>
      (name: name, read: () async => contents);

  String summary(String name) => Csv(lineDelimiter: '\r\n').encode([
    [for (final column in TripCsvColumn.values) column.header],
    [
      800,
      name,
      start.toIso8601String(),
      start.add(const Duration(minutes: 18)).toIso8601String(),
      '2.50',
      '18.0',
      '12.0',
      '6.0',
      '8.3',
      '25.2',
      '50.5',
      '-10.2',
      2,
    ],
  ]);

  test(
    'combines a CSV summary and route exports into one completed trip',
    () async {
      const name = 'Road, "west" & <park>\nEvening';
      final route = [fix(2), fix(3, filtered: 1), fix(8)];
      final json = await JsonExporter().export(tripName: name, points: route);
      final gpx = await GPXExporter().export(
        tripName: name,
        points: route.onRoute,
      );
      final files = [
        file('TRIP.GPX', gpx),
        file('trip.json', json),
        file('all_trips.csv', summary(name)),
      ];

      final result = await importer.importFiles(files);
      expect(result.failures, isEmpty);
      expect(
        (result.imported, result.routesAdded, result.duplicates),
        (1, 1, 1),
      );
      final trip = (await trips.getAll()).single;
      expect(trip.name, name);
      expect(trip.id, isNot(800));
      expect(trip.startTime!.isAtSameMomentAs(start), isTrue);
      expect(trip.totalDistance, 2500);
      expect(trip.endLatitude, route.last.latitude);
      expect(
        (await VehicleDao().getById(trip.vehicleId!))!.name,
        'Imported Trips',
      );

      final points = await LocationPointDao().getByTripId(trip.id!);
      expect(points.map((point) => point.isFiltered), [0, 1, 0]);
      expect(points.first.verticalAccuracy, 2);
      expect(points[1].speed, -1);
      expect(
        points.every((point) => point.tripId == trip.id && point.id! < 900),
        isTrue,
      );

      final retry = await importer.importFiles(files);
      expect(retry.failures, isEmpty);
      expect((retry.imported, retry.routesAdded, retry.duplicates), (0, 0, 3));
      expect(await trips.getAll(), hasLength(1));
    },
  );

  test('restores CSV totals without creating GPS points', () async {
    final result = await importer.importFiles([
      file('all_trips.csv', summary('West loop')),
    ]);
    expect(result.failures, isEmpty);
    expect(result.imported, 1);
    final trip = (await trips.getAll()).single;
    final points = await LocationPointDao().getByTripId(trip.id!);
    final analysis = const TripAnalyzer().analyze(trip: trip, route: points);
    expect(analysis.hasRoute, isFalse);
    expect(analysis.totalDistance, 2500);
    expect(analysis.movingDuration, const Duration(minutes: 12));
    expect(analysis.speed.max, closeTo(7, 0.0001));
    expect(trip.minElevation, -10.2);
  });

  test(
    'restores a legacy export folder using its CSV and trip subfolders',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'arclo-legacy-export-',
      );
      addTearDown(() => root.delete(recursive: true));
      await File(
        '${root.path}/all_trips.csv',
      ).writeAsString(summary('Legacy drive'));
      final routeFolder = await Directory('${root.path}/Legacy drive').create();
      await File('${routeFolder.path}/trip.json').writeAsString(
        await JsonExporter().export(
          tripName: 'Legacy drive',
          points: [fix(2), fix(8)],
        ),
      );
      final gpxFolder = await Directory('${root.path}/GPX only').create();
      await File('${gpxFolder.path}/trip.gpx').writeAsString(
        await GPXExporter().export(
          tripName: 'GPX only',
          points: [fix(200), fix(208)],
        ),
      );

      final result = await importer.importExportFolder(root);
      expect(result.failures, isEmpty);
      expect(result.imported, 2);
      expect(result.routesAdded, 1);
      final restored = await trips.getAll();
      expect(
        restored.map((trip) => trip.name),
        containsAll(['Legacy drive', 'GPX only']),
      );
      expect(
        restored
            .singleWhere((trip) => trip.name == 'Legacy drive')
            .totalDistance,
        2500,
      );
      for (final trip in restored) {
        expect(await LocationPointDao().getByTripId(trip.id!), hasLength(2));
      }
    },
  );

  test(
    'bulk export restores distinct trips with the same name and original route',
    () async {
      final root = await Directory.systemTemp.createTemp('arclo-round-trip-');
      addTearDown(() => root.delete(recursive: true));
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => root.path);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final vehicles = VehicleDao();
      final vehicleId = await vehicles.insert(
        const Vehicle(name: 'Camry', make: 'Toyota', registration: 'AR-123'),
      );
      final first = Trip(
        name: '=1+1',
        vehicleId: vehicleId,
        startTime: start,
        endTime: start.add(const Duration(seconds: 20)),
        createdAt: start,
        startLatitude: 28.6,
        startLongitude: 77.2,
        savedRoute: RouteView.original,
        pointCount: 2,
        notes: 'Road works',
        isFavorite: true,
        totalDistance: 126.75,
      );
      final firstId = await trips.insert(first);
      await LocationPointDao().insertBatch([
        for (final point in [fix(2), fix(3, filtered: 1), fix(8)])
          point.copyWith(tripId: firstId),
      ]);
      await StopDao().insert(
        RecordedStop(
          tripId: firstId,
          startTime: start.add(const Duration(seconds: 9)),
          endTime: start.add(const Duration(seconds: 15)),
          latitude: 28.6,
          longitude: 77.2,
          horizontalAccuracy: 5,
          averageAccuracy: 5,
          sampleCount: 4,
        ),
      );
      final nextDay = start.add(const Duration(days: 1));
      await trips.insert(
        Trip(
          name: first.name,
          vehicleId: vehicleId,
          startTime: nextDay,
          endTime: nextDay,
          createdAt: nextDay,
          startLatitude: 0,
          startLongitude: 0,
          totalDistance: 0,
        ),
      );

      final directory = Directory(await TripService.instance.exportAllTrips());
      final csv = await File('${directory.path}/all_trips.csv').readAsString();
      expect(csv, contains('"\'=1+1"'));
      await TripService.instance.clearAllTrips();
      await vehicles.delete(vehicleId);
      final result = await importer.importExportFolder(directory);
      expect(result.failures, isEmpty);
      expect(result.imported, 2);
      final restored = await trips.getAll();
      expect(restored, hasLength(2));
      final recorded = restored.singleWhere(
        (trip) => trip.notes == first.notes,
      );
      expect(recorded.savedRoute, RouteView.original);
      expect(recorded.name, first.name);
      expect(recorded.isFavorite, isTrue);
      expect(recorded.totalDistance, 126.75);
      expect(
        (await vehicles.getById(recorded.vehicleId!))?.registration,
        'AR-123',
      );
      final points = await LocationPointDao().getByTripId(recorded.id!);
      expect(points.map((point) => point.isFiltered), [0, 1, 0]);
      expect((await StopDao().forTrip(recorded.id!)).single.sampleCount, 4);
      expect((await importer.importExportFolder(directory)).duplicates, 2);
      expect(await trips.getAll(), hasLength(2));
    },
  );

  test(
    'reads legacy GPX names and keeps other files after a parse failure',
    () async {
      const name = 'A & B <west';
      final valid = await GPXExporter().export(
        tripName: name,
        points: [fix(1), fix(9)],
      );
      final legacy = valid.replaceAll('A &amp; B &lt;west', name);
      expect(legacy, isNot(valid));
      final result = await importer.importFiles([
        file('bad.json', '{"points":[{"latitude":200}]}'),
        file('legacy.gpx', legacy),
      ]);
      expect(result.failures.single, startsWith('bad.json'));
      expect(result.imported, 1);
      final trip = (await trips.getAll()).single;
      expect(trip.name, name);
      final points = await LocationPointDao().getByTripId(trip.id!);
      expect(points, hasLength(2));
      expect(points.last.speed, greaterThan(0));
    },
  );

  testWidgets('Settings import refreshes an open trip library', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 2400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final picker = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _Picker(
      _PickedCsv(summary('Picked from Settings')),
    );
    addTearDown(() => FilePickerPlatform.instance = picker);
    final showTrips = ValueNotifier(false);
    addTearDown(showTrips.dispose);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => ThemeProvider(),
          child: MaterialApp(
            home: ValueListenableBuilder<bool>(
              valueListenable: showTrips,
              builder: (context, showTrips, _) => IndexedStack(
                index: showTrips ? 1 : 0,
                children: const [SettingsScreen(), TripHistoryScreen()],
              ),
            ),
          ),
        ),
      );
      // Both screens load SQLite data on mount.
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    final row = find.text('Import Data');
    await tester.scrollUntilVisible(row, 300);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() async {
      final completed = Completer<void>();
      void onImport() => completed.complete();
      importer.addListener(onImport);
      try {
        await tester.tap(row);
        await completed.future.timeout(const Duration(seconds: 8));
      } finally {
        importer.removeListener(onImport);
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('1 trip imported'), findsOneWidget);
    showTrips.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text('Picked from Settings'),
      findsOneWidget,
      reason: tester
          .widgetList<Text>(find.byType(Text))
          .map((text) => text.data)
          .join(', '),
    );
    expect(tester.takeException(), isNull);
  });
}

class _Picker extends FilePickerPlatform {
  _Picker(this.file);

  final PlatformFile file;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => [file];
}

final class _PickedCsv extends PlatformFile {
  _PickedCsv(String contents) : bytes = utf8.encode(contents);

  final Uint8List bytes;

  @override
  String get name => 'all_trips.csv';

  @override
  Uri get uri => Uri.parse('content://files/all_trips.csv');

  @override
  Never get xFile => throw UnimplementedError();

  @override
  Future<int> length() async => bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => bytes;

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(bytes);
}
