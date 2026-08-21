import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/database/migrations.dart';
import 'package:car_tracker/database/tables/collections_table.dart';
import 'package:car_tracker/database/tables/fuel_tables.dart';
import 'package:car_tracker/database/tables/location_points_table.dart';
import 'package:car_tracker/database/tables/stops_table.dart';
import 'package:car_tracker/database/tables/trips_table.dart';
import 'package:car_tracker/database/tables/vehicles_table.dart';
import 'package:car_tracker/models/metric_definition.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/screens/trip_details/widgets/metric_info.dart';
import 'package:car_tracker/screens/trip_history/widgets/trip_summary_card.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/painted_alpha.dart';

/// A trip whose figures are easy to add up by hand:
/// 42 km, one hour total, 50 minutes moving, 108 km/h top speed.
Trip trip({
  double distance = 42000,
  double total = 3600,
  double moving = 3000,
  double? maxSpeed = 30,
}) {
  return Trip(
    name: 'Drive',
    vehicleId: 1,
    createdAt: DateTime(2026, 1, 1),
    startTime: DateTime(2026, 1, 1, 9),
    endTime: DateTime(2026, 1, 1, 10),
    startLatitude: 0,
    startLongitude: 0,
    totalDistance: distance,
    totalDuration: total,
    movingDuration: moving,
    maxSpeed: maxSpeed,
  );
}

Future<void> pump(
  WidgetTester tester,
  List<Trip> trips, {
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
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [TripSummaryCard(trips: trips)],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The rendered rectangle of a label, so a test can prove it is actually on
/// screen rather than merely present in the tree.
Rect rectOf(WidgetTester tester, String label) =>
    tester.getRect(find.text(label));

/// The six numbers two [trip] fixtures add up to, in card order.
const twoTripValues = ['2', '84.0', '2h 0m', '1h 40m', '42', '108'];

/// Asserts every number is on screen and actually painted.
///
/// The distinction matters: the card once rendered all six labels and units
/// while every number sat under an opacity of zero, so a presence-only check
/// passed against a card that showed nothing.
void expectValuesVisible(WidgetTester tester, List<String> values) {
  for (final value in values) {
    expect(find.text(value), findsOneWidget, reason: value);
    expect(
      paintedAlpha(tester, value),
      1.0,
      reason: '"$value" is in the tree but painted invisible',
    );
    final rect = rectOf(tester, value);
    expect(rect.width, greaterThan(0), reason: value);
    expect(rect.height, greaterThan(0), reason: value);
  }
}

void main() {
  group('the statistics are visible', () {
    testWidgets('all six current metrics appear', (tester) async {
      await pump(tester, [trip(), trip()]);

      // Trip count is the hero.
      expect(find.text('2'), findsOneWidget);
      expect(find.text('Trips'), findsOneWidget);

      // The five supporting stats.
      for (final label in [
        'Distance',
        'Total Time',
        'Moving',
        'Avg Speed',
        'Max Speed',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
    });

    testWidgets('every stat sits inside the card, not clipped out of it', (
      tester,
    ) async {
      await pump(tester, [trip(), trip()]);

      final card = tester.getRect(find.byType(TripSummaryCard));
      for (final label in [
        'Trips',
        'Distance',
        'Total Time',
        'Moving',
        'Avg Speed',
        'Max Speed',
      ]) {
        final rect = rectOf(tester, label);
        expect(
          card.contains(rect.topLeft) && card.contains(rect.bottomRight),
          isTrue,
          reason: '$label at $rect escapes the card at $card',
        );
        expect(rect.width, greaterThan(0), reason: label);
        expect(rect.height, greaterThan(0), reason: label);
      }
    });

    testWidgets('the numbers are the aggregates of the trips in view', (
      tester,
    ) async {
      await pump(tester, [trip(), trip()]);

      expect(find.text('2'), findsOneWidget); // trips
      expect(find.text('84.0'), findsOneWidget); // 2 x 42 km
      // Whole hours read "2h 0m", matching the format the card already used.
      expect(find.text('2h 0m'), findsOneWidget); // 2 x 1 h total
      expect(find.text('1h 40m'), findsOneWidget); // 2 x 50 min moving
      expect(find.text('42'), findsOneWidget); // 84 km in 2 h
      expect(find.text('108'), findsOneWidget); // 30 m/s
    });

    testWidgets('durations under an hour read as minutes', (tester) async {
      await pump(tester, [trip(total: 1800, moving: 1200)]);

      expect(find.text('30'), findsOneWidget);
      expect(find.text('20'), findsOneWidget);
      expect(find.text('min'), findsNWidgets(2));
    });

    testWidgets('an empty list reports zeros rather than NaN', (tester) async {
      await pump(tester, const []);

      expect(find.text('0'), findsWidgets);
      expect(tester.takeException(), isNull);
      // Average speed divides by total time, which is zero here.
      expect(find.textContaining('NaN'), findsNothing);
    });

    testWidgets('trips saved without a duration do not distort the average', (
      tester,
    ) async {
      await pump(tester, [trip(), trip(total: 0, moving: 0, distance: 0)]);

      // 42 km over the one hour that was actually recorded.
      expect(find.text('42'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the numbers are painted, not merely present', () {
    testWidgets('every value is visible alongside its label and unit', (
      tester,
    ) async {
      await pump(tester, [trip(), trip()]);

      expectValuesVisible(tester, twoTripValues);

      // The labels and units kept rendering throughout the regression, so a
      // test that only checked those would not have caught it. Assert both
      // halves so a future failure says which one went missing. Labels are
      // deliberately muted against the gradient, hence the threshold rather
      // than the full alpha the values get.
      for (final text in [
        'Trips',
        'Distance',
        'Total Time',
        'Moving',
        'Avg Speed',
        'Max Speed',
        'km',
      ]) {
        expect(paintedAlpha(tester, text), greaterThan(0.7), reason: text);
      }
    });

    testWidgets('one trip shows its numbers', (tester) async {
      await pump(tester, [trip()]);

      expectValuesVisible(tester, ['1', '42.0', '1h 0m', '50', '42', '108']);
    });

    testWidgets('an empty list still paints its zeros', (tester) async {
      await pump(tester, const []);

      expect(paintedAlpha(tester, '0.0'), 1.0); // distance
      expect(find.text('0'), findsWidgets); // count, durations, speeds
    });

    for (final brightness in Brightness.values) {
      testWidgets('values stay visible in ${brightness.name} mode', (
        tester,
      ) async {
        await pump(tester, [trip(), trip()], brightness: brightness);

        expectValuesVisible(tester, twoTripValues);
      });
    }

    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('values stay visible at ${scale}x on a narrow phone', (
        tester,
      ) async {
        await pump(tester, [trip(), trip()], scale: scale, width: 320);

        expectValuesVisible(tester, twoTripValues);
      });
    }
  });

  group('the info affordance survives', () {
    testWidgets('every stat still opens its own definition', (tester) async {
      await pump(tester, [trip()]);

      for (final id in [
        MetricId.historyTripCount,
        MetricId.historyTotalDistance,
        MetricId.historyTotalDuration,
        MetricId.historyDrivingTime,
        MetricId.historyAverageSpeed,
        MetricId.historyMaxSpeed,
      ]) {
        expect(
          find.bySemanticsLabel(
            RegExp(RegExp.escape(MetricDefinitions.semanticLabel(id))),
          ),
          findsOneWidget,
          reason: 'no info affordance for $id',
        );
      }
    });

    testWidgets('tapping a stat shows what it means', (tester) async {
      await pump(tester, [trip()]);

      await tester.tap(
        find.bySemanticsLabel(
          RegExp(
            RegExp.escape(
              MetricDefinitions.semanticLabel(MetricId.historyAverageSpeed),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          MetricDefinitions.of(MetricId.historyAverageSpeed).description,
        ),
        findsOneWidget,
      );
    });
  });

  group('the info button is its own control, not part of the icon', () {
    /// The five supporting stats and the icon each one leads with.
    const statIcons = <String, IconData>{
      'Distance': Icons.route_outlined,
      'Total Time': Icons.schedule_outlined,
      'Moving': Icons.navigation_outlined,
      'Avg Speed': Icons.trending_up_rounded,
      'Max Speed': Icons.speed_rounded,
    };

    /// The tile, its metric icon and its ⓘ, as painted.
    ///
    /// The ⓘ is located through the metric icon's own row rather than by
    /// index, so the test cannot quietly start measuring a different stat's
    /// glyph if the card is ever reordered.
    ({Rect tile, Rect icon, Rect info}) partsOf(
      WidgetTester tester,
      IconData metricIcon,
    ) {
      final iconFinder = find.byIcon(metricIcon);
      final row = find
          .ancestor(of: iconFinder, matching: find.byType(Row))
          .first;

      return (
        tile: tester.getRect(
          find
              .ancestor(of: iconFinder, matching: find.byType(MetricInfoTarget))
              .first,
        ),
        icon: tester.getRect(iconFinder),
        info: tester.getRect(
          find.descendant(
            of: row,
            matching: find.byIcon(Icons.info_outline_rounded),
          ),
        ),
      );
    }

    testWidgets('every metric leads with its icon and trails with its ⓘ', (
      tester,
    ) async {
      await pump(tester, [trip(), trip()]);

      for (final entry in statIcons.entries) {
        final parts = partsOf(tester, entry.value);

        expect(
          parts.icon.left - parts.tile.left,
          lessThanOrEqualTo(1),
          reason: '${entry.key}: the metric icon should lead the tile',
        );
        expect(
          parts.tile.right - parts.info.right,
          lessThanOrEqualTo(1),
          reason: '${entry.key}: the ⓘ should trail the tile',
        );
        expect(
          parts.icon.center.dx,
          lessThan(parts.tile.center.dx),
          reason: '${entry.key}: the icon belongs on the leading half',
        );
        expect(
          parts.info.center.dx,
          greaterThan(parts.tile.center.dx),
          reason: '${entry.key}: the ⓘ belongs on the trailing half',
        );
      }
    });

    testWidgets('the ⓘ never sits against the metric icon', (tester) async {
      await pump(tester, [trip(), trip()]);

      for (final entry in statIcons.entries) {
        final parts = partsOf(tester, entry.value);

        expect(
          parts.icon.overlaps(parts.info),
          isFalse,
          reason: '${entry.key}: the two glyphs overlap',
        );
        expect(
          parts.info.left - parts.icon.right,
          greaterThanOrEqualTo(AppSpacing.tight),
          reason: '${entry.key}: the two glyphs read as one two-part icon',
        );
      }
    });

    for (final width in [320.0, 375.0, 430.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets('they stay apart at ${width.toInt()}pt and ${scale}x', (
          tester,
        ) async {
          await pump(tester, [trip(), trip()], width: width, scale: scale);

          for (final entry in statIcons.entries) {
            final parts = partsOf(tester, entry.value);

            expect(
              parts.info.left - parts.icon.right,
              greaterThanOrEqualTo(AppSpacing.tight),
              reason: entry.key,
            );
            expect(
              parts.info.right,
              lessThanOrEqualTo(parts.tile.right + 1),
              reason: '${entry.key}: the ⓘ has been pushed out of its tile',
            );
          }

          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('the whole tile is still what opens the definition', (
      tester,
    ) async {
      await pump(tester, [trip(), trip()]);

      // Tapping the value, nowhere near the ⓘ, still works: the affordance
      // marks the tile rather than shrinking the target down to itself.
      await tester.tap(find.text('Distance'));
      await tester.pumpAndSettle();

      expect(
        find.text(MetricDefinitions.of(MetricId.historyTotalDistance).title),
        findsWidgets,
      );
    });

    testWidgets('all six ⓘ affordances are still there', (tester) async {
      await pump(tester, [trip(), trip()]);

      expect(find.byIcon(Icons.info_outline_rounded), findsNWidgets(6));
    });
  });

  group('layout holds up', () {
    for (final width in [320.0, 375.0, 430.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets('${width.toInt()}pt at ${scale}x does not overflow', (
          tester,
        ) async {
          await pump(tester, [trip(), trip()], scale: scale, width: width);

          expect(tester.takeException(), isNull);
          // Still all there, however tight it gets.
          for (final label in ['Distance', 'Avg Speed', 'Max Speed']) {
            expect(find.text(label), findsOneWidget, reason: label);
          }
        });
      }
    }

    testWidgets('large text reflows to two columns rather than clipping', (
      tester,
    ) async {
      await pump(tester, [trip(), trip()], scale: 2.0, width: 320);

      final distance = rectOf(tester, 'Distance');
      final totalTime = rectOf(tester, 'Total Time');
      final moving = rectOf(tester, 'Moving');

      // Two per row: the second stat sits beside the first, and the third
      // has dropped to the next line. Compared structurally rather than by
      // pixel, since each stat scales its own text down independently.
      expect(totalTime.left, greaterThan(distance.left));
      expect(totalTime.top, closeTo(distance.top, 30));
      expect(moving.left, closeTo(distance.left, 1));
      expect(moving.top, greaterThan(distance.bottom));
    });

    for (final brightness in Brightness.values) {
      testWidgets('renders in ${brightness.name} mode', (tester) async {
        await pump(tester, [trip()], brightness: brightness);

        expect(tester.takeException(), isNull);
        expect(find.text('Max Speed'), findsOneWidget);
      });
    }
  });

  // Fixtures constructed in Dart can hide a problem in the round trip through
  // SQLite. These trips take the real path: written with Trip.toMap, read back
  // with Trip.fromMap out of the live schema, then handed to the card exactly
  // as Trip History hands it the rows it loaded.
  group('with trips read back out of a real database', () {
    setUpAll(sqfliteFfiInit);

    late Database db;
    late List<Trip> stored;

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: DatabaseConstants.databaseVersion,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON;'),
          onCreate: (db, _) async {
            await db.execute(VehiclesTable.createTable);
            await db.execute(TripsTable.createTable);
            await db.execute(LocationPointsTable.createTable);
            await db.execute(CollectionsTable.createTable);
            await db.execute(TripCollectionsTable.createTable);
            await db.execute(FuelEntriesTable.createTable);
            await db.execute(OdometerReadingsTable.createTable);
            await db.execute(StopsTable.createTable);
            await DatabaseMigrations.createCollectionIndexes(db);
            await DatabaseMigrations.createFuelIndexes(db);
            await DatabaseMigrations.createStopIndexes(db);
          },
        ),
      );

      final vehicleId = await db.insert(DatabaseConstants.vehiclesTable, {
        DatabaseConstants.vehicleName: 'Camry',
      });

      // A morning commute and a longer evening drive.
      final trips = [
        Trip(
          name: 'Commute',
          vehicleId: vehicleId,
          createdAt: DateTime(2026, 8, 15, 9),
          startTime: DateTime(2026, 8, 15, 9),
          endTime: DateTime(2026, 8, 15, 9, 30),
          startLatitude: 12.9,
          startLongitude: 77.5,
          totalDistance: 12600,
          totalDuration: 1800,
          movingDuration: 1500,
          maxSpeed: 18.9,
        ),
        Trip(
          name: 'Evening drive',
          vehicleId: vehicleId,
          createdAt: DateTime(2026, 8, 15, 18),
          startTime: DateTime(2026, 8, 15, 18),
          endTime: DateTime(2026, 8, 15, 19, 30),
          startLatitude: 12.9,
          startLongitude: 77.5,
          totalDistance: 71400,
          totalDuration: 5400,
          movingDuration: 4800,
          maxSpeed: 30,
        ),
      ];

      for (final t in trips) {
        final row = t.toMap()..remove(DatabaseConstants.tripId);
        await db.insert(DatabaseConstants.tripsTable, row);
      }

      final rows = await db.query(
        DatabaseConstants.tripsTable,
        orderBy: '${DatabaseConstants.tripStartTime} DESC',
      );
      stored = rows.map(Trip.fromMap).toList();
    });

    tearDown(() => db.close());

    testWidgets('the card shows all six numbers from the stored rows', (
      tester,
    ) async {
      expect(stored, hasLength(2));
      await pump(tester, stored);

      expectValuesVisible(tester, [
        '2', // trips
        '84.0', // 12.6 km + 71.4 km
        '2h 0m', // 30 min + 90 min
        '1h 45m', // 25 min + 80 min
        '42', // 84 km in 2 h
        '108', // 30 m/s
      ]);
    });

    testWidgets('a single stored trip shows its numbers', (tester) async {
      // Newest first, so this is the evening drive.
      await pump(tester, [stored.first]);

      expectValuesVisible(tester, [
        '1', // trips
        '71.4', // km
        '1h 30m', // total
        '1h 20m', // moving
        '48', // 71.4 km in 1.5 h
        '108', // 30 m/s
      ]);
    });
  });
}
