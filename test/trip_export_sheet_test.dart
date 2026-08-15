import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_export_sheet.dart';
import 'package:car_tracker/services/export/export_service.dart';
import 'package:car_tracker/services/trip/trip_management_service.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Trip trip({String name = 'Oman road trip', int? id = 7}) {
  return Trip(
    id: id,
    name: name,
    vehicleId: 1,
    startTime: DateTime.utc(2026, 1, 1, 8),
    endTime: DateTime.utc(2026, 1, 1, 9),
    createdAt: DateTime.utc(2026, 1, 1),
    startLatitude: 0,
    startLongitude: 0,
  );
}

void main() {
  group('save format choices', () {
    test('GPX and JSON each map to exactly one format', () {
      expect(SaveFormatChoice.gpx.formats, {TripExportFormat.gpx});
      expect(SaveFormatChoice.json.formats, {TripExportFormat.json});
    });

    test('All maps to both supported formats', () {
      expect(SaveFormatChoice.all.formats, {
        TripExportFormat.gpx,
        TripExportFormat.json,
      });
      expect(
        SaveFormatChoice.all.formats.length,
        TripExportFormat.values.length,
      );
    });

    test('labels read as the user expects', () {
      expect(
        SaveFormatChoice.values.map((c) => c.label).toList(),
        ['GPX', 'JSON', 'All'],
      );
    });

    test('file extensions are correct', () {
      expect(TripExportFormat.gpx.extension, 'gpx');
      expect(TripExportFormat.json.extension, 'json');
    });
  });

  group('export naming', () {
    test('uses the trip name', () {
      expect(
        TripManagementService.displayName(trip(name: 'Dubai to Hatta')),
        'Dubai to Hatta',
      );
    });

    test('falls back to the id when the name is blank', () {
      expect(TripManagementService.displayName(trip(name: '   ')), 'Trip 7');
    });

    test('trims a padded name', () {
      expect(
        TripManagementService.displayName(trip(name: '  Salalah  ')),
        'Salalah',
      );
    });
  });

  group('export sheet UI', () {
    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showTripExportSheet(context, trip: trip()),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('shows both tiles with their own selectors', (tester) async {
      await open(tester);

      expect(find.text('Share Trip'), findsOneWidget);
      expect(find.text('Save Trip'), findsOneWidget);
      expect(find.text('Save this trip to your device'), findsOneWidget);

      // Share offers two formats, Save offers three, so GPX/JSON appear twice
      // and All only once.
      expect(find.text('GPX'), findsNWidgets(2));
      expect(find.text('JSON'), findsNWidgets(2));
      expect(find.text('All'), findsOneWidget);
    });

    testWidgets('Share does not offer All', (tester) async {
      await open(tester);

      // The single "All" belongs to the Save tile, which sits below Share.
      final allY = tester.getCenter(find.text('All')).dy;
      final saveTitleY = tester.getCenter(find.text('Save Trip')).dy;
      final shareTitleY = tester.getCenter(find.text('Share Trip')).dy;

      expect(shareTitleY, lessThan(saveTitleY));
      expect(allY, greaterThan(saveTitleY));
    });

    testWidgets('Save defaults to All and can be changed', (tester) async {
      await open(tester);

      // Save defaults to All, which the helper text spells out.
      expect(
        find.text('Saves both files in one step. Choose Save to Files.'),
        findsOneWidget,
      );

      // Tap GPX in the Save tile (the lower of the two GPX segments).
      await tester.tap(find.text('GPX').last);
      await tester.pumpAndSettle();

      expect(
        find.text('Saves both files in one step. Choose Save to Files.'),
        findsNothing,
      );
      expect(
        find.text('Choose Save to Files in the sheet that appears.'),
        findsOneWidget,
      );
    });

    testWidgets('both action buttons are present', (tester) async {
      await open(tester);

      expect(find.text('Share'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      expect(find.byType(SpringButton), findsNWidgets(2));
    });

    testWidgets('renders without overflow on a small screen', (tester) async {
      tester.view.physicalSize = const Size(750, 1334);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      await open(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('Save Trip'), findsOneWidget);
    });

    testWidgets('renders at large text scale without overflow', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: 1.8,
            maxScaleFactor: 1.8,
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showTripExportSheet(context, trip: trip()),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('All'), findsOneWidget);
    });
  });
}
