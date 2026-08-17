import 'package:car_tracker/database/dao/trip_dao.dart';
import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/screens/trip_history/trip_history_screen.dart';
import 'package:car_tracker/screens/trip_history/widgets/trip_summary_card.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Advances a bounded number of frames, long enough for the screen's initial
/// SQLite load to land.
Future<void> settle(WidgetTester tester, {int frames = 10}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<int> addVehicle(String name) async =>
    (await VehicleService.instance.createVehicle(Vehicle(name: name)))!;

Future<void> addTrip({
  required String name,
  required int vehicleId,
  required DateTime start,
  double distance = 10000,
  double duration = 1800,
  double moving = 1500,
  double maxSpeed = 20,
  bool favorite = false,
}) async {
  await TripDao().insert(
    Trip(
      name: name,
      vehicleId: vehicleId,
      createdAt: start,
      startTime: start,
      endTime: start.add(Duration(seconds: duration.round())),
      startLatitude: 12.9,
      startLongitude: 77.5,
      totalDistance: distance,
      totalDuration: duration,
      movingDuration: moving,
      maxSpeed: maxSpeed,
      isFavorite: favorite,
    ),
  );
}

Future<void> pumpHistory(
  WidgetTester tester, {
  Future<void> Function()? seed,
  double scale = 1.0,
  double width = 390,
}) async {
  // Tall enough that the whole seeded list is inside the viewport. The list
  // is lazy, so anything below the fold genuinely is not built, and a short
  // viewport would make content assertions fail for the wrong reason.
  tester.view.physicalSize = Size(width * 3, 2400 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  // The screen loads trips, vehicles and collections from SQLite in initState.
  // Real database I/O does not advance under tester.pump(), which drives a
  // fake clock, so the load has to happen inside runAsync.
  await tester.runAsync(() async {
    // Seeding runs here too: a testWidgets body is itself a fake-async zone,
    // so an awaited database write outside runAsync never completes.
    if (seed != null) await seed();

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: scale,
          maxScaleFactor: scale,
          child: child!,
        ),
        home: const TripHistoryScreen(),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 400));
  });
  await settle(tester);
}

Future<void> type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await settle(tester);
}

Future<void> chooseScope(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late int camry;
  late int civic;

  setUpAll(() async {
    sqfliteFfiInit();
    sqflite.databaseFactory = databaseFactoryFfi;
    await sqflite.databaseFactory.deleteDatabase(
      join(await sqflite.getDatabasesPath(), DatabaseConstants.databaseName),
    );

    camry = await addVehicle('Camry');
    civic = await addVehicle('Civic');
  });

  /// Cleared between tests so each one owns its data.
  tearDown(() async {
    final db = await TripDao().db;
    await db.delete(DatabaseConstants.tripsTable);
  });

  Future<void> seedThreeMonths() async {
    await addTrip(
      name: 'Airport run',
      vehicleId: camry,
      start: DateTime(2026, 8, 16, 9),
      distance: 42000,
      duration: 3600,
      moving: 3000,
      maxSpeed: 30,
    );
    await addTrip(
      name: 'Grocery trip',
      vehicleId: camry,
      start: DateTime(2026, 8, 2, 10),
      distance: 8000,
      duration: 1200,
      moving: 900,
      maxSpeed: 15,
      favorite: true,
    );
    await addTrip(
      name: 'Beach drive',
      vehicleId: civic,
      start: DateTime(2026, 7, 20, 8),
      distance: 60000,
      duration: 5400,
      moving: 4800,
      maxSpeed: 33,
    );
    await addTrip(
      name: 'Old commute',
      vehicleId: civic,
      start: DateTime(2025, 12, 30, 7),
      distance: 5000,
      duration: 900,
      moving: 800,
      maxSpeed: 12,
    );
  }

  group('month grouping', () {
    testWidgets('trips are filed under month headings, newest month first', (
      tester,
    ) async {
      await pumpHistory(tester, seed: seedThreeMonths);

      final august = tester.getRect(find.text('AUGUST 2026'));
      final july = tester.getRect(find.text('JULY 2026'));

      expect(august.top, lessThan(july.top));
      expect(find.text('DECEMBER 2025'), findsOneWidget);
    });

    testWidgets('newest trip first inside a month', (tester) async {
      await pumpHistory(tester, seed: seedThreeMonths);

      final newer = tester.getRect(find.text('Airport run'));
      final older = tester.getRect(find.text('Grocery trip'));

      expect(newer.top, lessThan(older.top));
    });

    testWidgets('each trip appears once', (tester) async {
      await pumpHistory(tester, seed: seedThreeMonths);

      for (final name in ['Airport run', 'Grocery trip', 'Beach drive']) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
    });

    testWidgets('the list is built lazily', (tester) async {
      await pumpHistory(tester, seed: seedThreeMonths);

      // A builder, not a materialised child list: with hundreds of trips the
      // difference is every card being constructed before the first frame.
      expect(find.byType(ListView), findsOneWidget);
      final list = tester.widget<ListView>(find.byType(ListView));
      expect(list.childrenDelegate, isA<SliverChildBuilderDelegate>());
    });
  });

  group('search', () {
    testWidgets('matches a trip name', (tester) async {
      await pumpHistory(tester, seed: seedThreeMonths);

      await type(tester, 'beach');

      expect(find.text('Beach drive'), findsOneWidget);
      expect(find.text('Airport run'), findsNothing);
    });

    testWidgets('matches a vehicle name', (tester) async {
      await pumpHistory(tester, seed: seedThreeMonths);

      // "Civic" appears in no trip name; only the vehicle carries it.
      await type(tester, 'civic');

      expect(find.text('Beach drive'), findsOneWidget);
      expect(find.text('Old commute'), findsOneWidget);
      expect(find.text('Airport run'), findsNothing);
      expect(find.text('Grocery trip'), findsNothing);
    });

    testWidgets('is case insensitive', (tester) async {
      await pumpHistory(tester, seed: seedThreeMonths);

      await type(tester, 'AIRPORT');

      expect(find.text('Airport run'), findsOneWidget);
    });

    testWidgets('no match says so, and offers to clear the search', (
      tester,
    ) async {
      await pumpHistory(tester, seed: seedThreeMonths);

      await type(tester, 'submarine');

      expect(find.text('No Matching Trips'), findsOneWidget);
      expect(find.textContaining('submarine'), findsWidgets);
      expect(find.text('Clear Search'), findsOneWidget);
    });

    testWidgets('clearing the search brings everything back', (tester) async {
      await pumpHistory(tester, seed: seedThreeMonths);

      await type(tester, 'submarine');
      await tester.tap(find.text('Clear Search'));
      await settle(tester);

      expect(find.text('Airport run'), findsOneWidget);
      expect(find.text('Beach drive'), findsOneWidget);
    });
  });

  group('scope', () {
    testWidgets('favorites shows only favourited trips', (tester) async {
      await pumpHistory(tester, seed: seedThreeMonths);

      await chooseScope(tester, 'Favorites');

      expect(find.text('Grocery trip'), findsOneWidget);
      expect(find.text('Airport run'), findsNothing);
    });

    testWidgets('an empty favorites tab reads as its own state', (
      tester,
    ) async {
      await pumpHistory(
        tester,
        seed: () async {
          await addTrip(
            name: 'Nothing starred',
            vehicleId: camry,
            start: DateTime(2026, 8, 1),
          );
        },
      );

      await chooseScope(tester, 'Favorites');

      expect(find.text('No Favorite Trips'), findsOneWidget);
      // Nothing to clear here — offering "Clear Filters" would be a lie.
      expect(find.text('Clear Filters'), findsNothing);
      expect(find.text('No Trips Yet'), findsNothing);
    });

    testWidgets('an empty library is different again', (tester) async {
      await pumpHistory(tester);

      expect(find.text('No Trips Yet'), findsOneWidget);
      expect(find.text('Start Recording'), findsOneWidget);
    });
  });

  group('composition', () {
    testWidgets('search narrows within favorites', (tester) async {
      await pumpHistory(
        tester,
        seed: () async {
          await addTrip(
            name: 'Starred airport',
            vehicleId: camry,
            start: DateTime(2026, 8, 10),
            favorite: true,
          );
          await addTrip(
            name: 'Starred beach',
            vehicleId: camry,
            start: DateTime(2026, 8, 9),
            favorite: true,
          );
          await addTrip(
            name: 'Plain airport',
            vehicleId: camry,
            start: DateTime(2026, 8, 8),
          );
        },
      );

      await chooseScope(tester, 'Favorites');
      await type(tester, 'airport');

      expect(find.text('Starred airport'), findsOneWidget);
      expect(find.text('Starred beach'), findsNothing);
      expect(find.text('Plain airport'), findsNothing);
    });

    testWidgets('a search inside favorites that matches nothing says so', (
      tester,
    ) async {
      await pumpHistory(
        tester,
        seed: () async {
          await addTrip(
            name: 'Starred',
            vehicleId: camry,
            start: DateTime(2026, 8, 10),
            favorite: true,
          );
        },
      );

      await chooseScope(tester, 'Favorites');
      await type(tester, 'submarine');

      // Search is the narrower cause, so it wins over the favorites message.
      expect(find.text('No Matching Trips'), findsOneWidget);
    });
  });

  group('the summary reflects what is on screen', () {
    testWidgets('the whole library when nothing is narrowed', (tester) async {
      await pumpHistory(tester, seed: seedThreeMonths);

      expect(find.byType(TripSummaryCard), findsOneWidget);
      expect(find.text('4'), findsOneWidget); // trips
      // 42 + 8 + 60 + 5 km
      expect(find.text('115'), findsOneWidget);
    });

    testWidgets('and only the search results when there is a search', (
      tester,
    ) async {
      await pumpHistory(tester, seed: seedThreeMonths);

      await type(tester, 'civic');

      // Beach 60 km + Old commute 5 km over 5400 s + 900 s.
      expect(find.text('2'), findsOneWidget);
      expect(find.text('65.0'), findsOneWidget);
      // Aggregate distance over aggregate duration, not a mean of means:
      // 65000 m / 6300 s = 10.3 m/s = 37 km/h. Averaging the two trips'
      // own averages would give 40.
      expect(find.text('37'), findsOneWidget);
      // Highest single trip maximum, not a sum or a mean.
      expect(find.text('119'), findsOneWidget); // 33 m/s
    });

    testWidgets('and the favourites when the scope is favourites', (
      tester,
    ) async {
      await pumpHistory(tester, seed: seedThreeMonths);

      await chooseScope(tester, 'Favorites');

      expect(find.text('1'), findsOneWidget); // one favourite
      expect(find.text('8.0'), findsOneWidget); // its 8 km
    });
  });

  // Swipe-to-delete is not covered here on purpose. The confirm dialog is
  // raised from inside a pumped gesture, so the `await` on the SQLite delete
  // that follows it lives in the test's fake-async zone and never resolves —
  // the flow cannot complete in a widget test regardless of how it is driven.
  // Deletion itself is covered against a real database in
  // trip_management_db_test.dart, and the list/summary rebuild it triggers is
  // the same path the search and scope tests above exercise.

  group('accessibility and layout', () {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('no overflow at ${scale}x on a narrow phone', (tester) async {
        await pumpHistory(
          tester,
          seed: seedThreeMonths,
          scale: scale,
          width: 320,
        );

        expect(tester.takeException(), isNull);
        expect(find.text('AUGUST 2026'), findsOneWidget);
      });
    }

    testWidgets('the search field stays usable at 2.0x', (tester) async {
      await pumpHistory(tester, seed: seedThreeMonths, scale: 2.0, width: 320);

      await type(tester, 'beach');

      expect(tester.takeException(), isNull);
      expect(find.text('Beach drive'), findsOneWidget);
    });

    testWidgets('month headings are announced as headers', (tester) async {
      await pumpHistory(tester, seed: seedThreeMonths);

      final header = tester.getSemantics(find.text('AUGUST 2026'));
      expect(header.flagsCollection.isHeader, isTrue);
    });
  });
}
