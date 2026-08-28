import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/trip_segment.dart';
import 'package:car_tracker/screens/home/widgets/travel_mode_selector.dart';
import 'package:car_tracker/screens/home/widgets/travel_mode_sheet.dart';
import 'package:car_tracker/screens/trip_details/widgets/travel_mode_section.dart';
import 'package:car_tracker/screens/trip_history/widgets/trip_card.dart';
import 'package:car_tracker/services/trip/trip_segment_statistics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'package:flutter_test/flutter_test.dart';

import 'support/test_database.dart';

final DateTime t0 = DateTime.utc(2026, 8, 20, 8, 0, 0);

TripSegment segment(
  TravelMode mode, {
  required int fromMinute,
  int? toMinute,
}) {
  return TripSegment(
    tripId: 1,
    travelMode: mode,
    startTime: t0.add(Duration(minutes: fromMinute)),
    endTime: toMinute == null ? null : t0.add(Duration(minutes: toMinute)),
  );
}

LocationPoint at({required int minute, required double north}) {
  return LocationPoint(
    latitude: north / 111190.0,
    longitude: 0,
    altitude: 10,
    speed: 5,
    bearing: 0,
    accuracy: 3,
    timestamp: t0.add(Duration(minutes: minute)),
  );
}

Trip trip({TravelMode? mode}) => Trip(
  id: 1,
  name: 'Commute',
  vehicleId: 1,
  createdAt: t0,
  startTime: t0,
  endTime: t0.add(const Duration(minutes: 90)),
  startLatitude: 12.9,
  startLongitude: 77.5,
  totalDistance: 52400,
  travelMode: mode,
);

Future<void> pump(
  WidgetTester tester,
  Widget child, {
  double width = 390,
  double scale = 1.0,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = Size(width * 3, 900 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      builder: (context, inner) => MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: inner!,
      ),
      home: Scaffold(
        backgroundColor: brightness == Brightness.dark
            ? AppColors.dark.background
            : AppColors.light.background,
        // Both of these live inside a scrolling list on the real screens, so
        // the harness gives them the same unbounded height. Without it a
        // section that legitimately grows at 2x text reads as an overflow.
        body: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 50, 62, 0),
              child: child,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

SemanticsProperties? propertiesWithLabel(WidgetTester tester, String prefix) {
  for (final widget in tester.widgetList<Semantics>(find.byType(Semantics))) {
    if (widget.properties.label?.startsWith(prefix) ?? false) {
      return widget.properties;
    }
  }
  return null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => useIsolatedDatabase('trip_segment_ui'));

  // ------------------------------------------------- the chip while recording

  group('the active-mode chip', () {
    testWidgets('names the mode in force, not an abbreviation', (tester) async {
      await pump(
        tester,
        ActiveTravelModeChip(mode: TravelMode.train, onTap: () {}),
      );

      // The compact control has room for the full word, and "which mode am I
      // recording as" is the question it exists to answer.
      expect(find.text(TravelMode.train.label), findsOneWidget);
      expect(find.byIcon(TravelMode.train.icon), findsOneWidget);
    });

    testWidgets('opens the choices on a single tap', (tester) async {
      var taps = 0;
      await pump(
        tester,
        ActiveTravelModeChip(mode: TravelMode.train, onTap: () => taps++),
      );

      await tester.tap(find.byType(ActiveTravelModeChip));
      await tester.pump();

      expect(taps, 1);
    });

    testWidgets('says what it is and what tapping does', (tester) async {
      await pump(
        tester,
        ActiveTravelModeChip(mode: TravelMode.car, onTap: () {}),
      );

      final properties = propertiesWithLabel(tester, 'Travel mode,');
      expect(properties, isNotNull);
      expect(properties!.label, contains(TravelMode.car.label));
      expect(properties.hint, 'Change travel mode');
      expect(properties.button, isTrue);
    });

    testWidgets('is inert while the pipeline is being built', (tester) async {
      var taps = 0;
      await pump(
        tester,
        ActiveTravelModeChip(
          mode: TravelMode.car,
          onTap: () => taps++,
          enabled: false,
        ),
      );

      await tester.tap(find.byType(ActiveTravelModeChip));
      await tester.pump();

      expect(taps, 0);
      expect(propertiesWithLabel(tester, 'Travel mode,')!.enabled, isFalse);
    });

    for (final width in [320.0, 390.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets('${width.toInt()}pt at ${scale}x does not overflow', (
          tester,
        ) async {
          await pump(
            tester,
            // The longest label, which is what has to fit.
            ActiveTravelModeChip(mode: TravelMode.cycling, onTap: () {}),
            width: width,
            scale: scale,
          );

          expect(tester.takeException(), isNull);
          expect(find.byType(ActiveTravelModeChip), findsOneWidget);
          expect(
            tester.getRect(find.byType(ActiveTravelModeChip)).right,
            lessThanOrEqualTo(width),
          );
        });
      }
    }

    testWidgets('renders in dark mode', (tester) async {
      await pump(
        tester,
        ActiveTravelModeChip(mode: TravelMode.train, onTap: () {}),
        brightness: Brightness.dark,
      );

      expect(tester.takeException(), isNull);
      expect(find.text(TravelMode.train.label), findsOneWidget);
    });
  });

  // ------------------------------------------------------------- the sheet

  group('the mode sheet', () {
    testWidgets('offers all four, and returns the one tapped', (tester) async {
      TravelMode? chosen;

      await pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              chosen = await showTravelModeSheet(
                context,
                selected: TravelMode.train,
                title: 'Travel Mode',
                subtitle: 'Changes how the rest of this journey is recorded.',
              );
            },
            child: const Text('open'),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      for (final mode in TravelMode.values) {
        expect(find.text(mode.label), findsWidgets, reason: mode.name);
      }

      await tester.tap(find.text(TravelMode.car.label).last);
      await tester.pumpAndSettle();

      expect(chosen, TravelMode.car);
    });

    testWidgets('asks nothing further once a mode is tapped', (tester) async {
      await pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showTravelModeSheet(
              context,
              selected: TravelMode.walking,
              title: 'Travel Mode',
              subtitle: 'Changes how the rest of this journey is recorded.',
            ),
            child: const Text('open'),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(TravelMode.car.label).last);
      await tester.pumpAndSettle();

      // No confirmation. Someone changing mode is getting off a train, and a
      // dialog would turn a two-tap action into a negotiation.
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Confirm'), findsNothing);
      expect(find.byType(TravelModeSheet), findsNothing);
    });
  });

  // --------------------------------------------------- Trip Details section

  group('the Trip Details breakdown', () {
    List<SegmentSummary> journey() => TripSegmentStatistics.summarise(
      segments: [
        segment(TravelMode.walking, fromMinute: 0, toMinute: 22),
        segment(TravelMode.train, fromMinute: 22, toMinute: 74),
        segment(TravelMode.car, fromMinute: 74, toMinute: 91),
      ],
      route: [
        at(minute: 0, north: 0),
        at(minute: 22, north: 2100),
        at(minute: 74, north: 47300),
        at(minute: 91, north: 52400),
      ],
    );

    testWidgets('lists every mode, in the order travelled', (tester) async {
      await pump(tester, TravelModeSection(summaries: journey()));

      expect(find.text(TravelMode.walking.label), findsOneWidget);
      expect(find.text(TravelMode.train.label), findsOneWidget);
      expect(find.text(TravelMode.car.label), findsOneWidget);

      final walking = tester.getRect(find.text(TravelMode.walking.label));
      final train = tester.getRect(find.text(TravelMode.train.label));
      final car = tester.getRect(find.text(TravelMode.car.label));

      expect(walking.top, lessThan(train.top));
      expect(train.top, lessThan(car.top));
    });

    testWidgets('summarises the journey in one line', (tester) async {
      await pump(tester, TravelModeSection(summaries: journey()));
      expect(find.text('Walking → Train → Car'), findsOneWidget);
    });

    testWidgets('gives each mode its own distance and time', (tester) async {
      await pump(tester, TravelModeSection(summaries: journey()));

      // 2.1 km walked, 45.2 km by train, 5.1 km driven.
      expect(find.textContaining('2.10 km'), findsOneWidget);
      expect(find.textContaining('45.2 km'), findsOneWidget);
      expect(find.textContaining('5.10 km'), findsOneWidget);
      expect(find.textContaining('22m'), findsOneWidget);
    });

    test('the parts add up to the whole', () {
      final route = [
        at(minute: 0, north: 0),
        at(minute: 22, north: 2100),
        at(minute: 74, north: 47300),
        at(minute: 91, north: 52400),
      ];

      final parts = TripSegmentStatistics.summarise(
        segments: [
          segment(TravelMode.walking, fromMinute: 0, toMinute: 22),
          segment(TravelMode.train, fromMinute: 22, toMinute: 74),
          segment(TravelMode.car, fromMinute: 74, toMinute: 91),
        ],
        route: route,
      ).fold<double>(0, (sum, s) => sum + s.distance);

      // Measured against the same route treated as one segment, rather than
      // against a number worked out by hand: every leg is credited to exactly
      // one segment, so a breakdown that does not sum to its own headline is
      // impossible by construction.
      final whole = TripSegmentStatistics.summarise(
        segments: [segment(TravelMode.car, fromMinute: 0, toMinute: 91)],
        route: route,
      ).single.distance;

      expect(parts, closeTo(whole, 0.001));
    });

    test('the fix at a boundary belongs to the mode that was in force', () {
      // A mode change is stamped from the last fix the recorder saw, and that
      // fix was observed under the old mode. Crediting it forwards would give
      // the walk to the station to the train.
      final summaries = journey();
      expect(summaries.first.distance, greaterThan(2000));
      expect(summaries.first.pointCount, 2);
    });

    test('a single-mode journey shows no breakdown at all', () {
      final single = TripSegmentStatistics.summarise(
        segments: [segment(TravelMode.car, fromMinute: 0, toMinute: 91)],
        route: [at(minute: 0, north: 0), at(minute: 91, north: 52400)],
      );

      // A heading over one row repeating what the trip already says is
      // clutter, and every trip recorded before segments existed is that trip.
      expect(TravelModeSection.isWorthShowing(single), isFalse);
      expect(TravelModeSection.isWorthShowing(journey()), isTrue);
    });

    test('an open segment is measured to its last point, not to now', () {
      final summaries = TripSegmentStatistics.summarise(
        segments: [
          segment(TravelMode.walking, fromMinute: 0, toMinute: 22),
          segment(TravelMode.train, fromMinute: 22),
        ],
        route: [at(minute: 0, north: 0), at(minute: 40, north: 20000)],
      );

      expect(summaries.last.duration, const Duration(minutes: 18));
    });

    testWidgets('survives 320pt at 2x text', (tester) async {
      await pump(
        tester,
        TravelModeSection(summaries: journey()),
        width: 320,
        scale: 2.0,
      );

      expect(tester.takeException(), isNull);
      expect(find.text(TravelMode.train.label), findsOneWidget);
    });

    testWidgets('renders in dark mode', (tester) async {
      await pump(
        tester,
        TravelModeSection(summaries: journey()),
        brightness: Brightness.dark,
      );

      expect(tester.takeException(), isNull);
    });
  });

  // ---------------------------------------------------------- Trip History

  group('the history card', () {
    testWidgets('a multi-mode journey is still one card', (tester) async {
      await pump(
        tester,
        TripCard(
          trip: trip(mode: TravelMode.walking),
          travelModes: const [
            TravelMode.walking,
            TravelMode.train,
            TravelMode.car,
          ],
        ),
        width: 390,
      );

      expect(find.byType(TripCard), findsOneWidget);
      expect(find.text('Commute'), findsOneWidget);
    });

    testWidgets('and shows the modes it was travelled by', (tester) async {
      await pump(
        tester,
        TripCard(
          trip: trip(mode: TravelMode.walking),
          travelModes: const [
            TravelMode.walking,
            TravelMode.train,
            TravelMode.car,
          ],
        ),
      );

      expect(find.byIcon(TravelMode.walking.icon), findsOneWidget);
      expect(find.byIcon(TravelMode.train.icon), findsOneWidget);
      expect(find.byIcon(TravelMode.car.icon), findsOneWidget);
    });

    testWidgets('a single-mode journey is left uncluttered', (tester) async {
      await pump(
        tester,
        TripCard(
          trip: trip(mode: TravelMode.car),
          travelModes: const [TravelMode.car],
        ),
      );

      // An icon on every card would be decoration, not information.
      expect(find.byIcon(TravelMode.car.icon), findsNothing);
    });

    testWidgets('and so is one recorded before segments existed', (
      tester,
    ) async {
      await pump(tester, TripCard(trip: trip()));

      expect(find.byIcon(TravelMode.car.icon), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a screen reader hears the journey, not just the name', (
      tester,
    ) async {
      await pump(
        tester,
        TripCard(
          trip: trip(mode: TravelMode.walking),
          travelModes: const [TravelMode.walking, TravelMode.train],
        ),
      );

      final properties = propertiesWithLabel(tester, 'Trip Commute');
      expect(properties, isNotNull);
      expect(properties!.label, contains('Walking then Train'));
    });

    testWidgets('survives 320pt at 2x text', (tester) async {
      await pump(
        tester,
        TripCard(
          trip: trip(mode: TravelMode.walking),
          travelModes: const [
            TravelMode.walking,
            TravelMode.train,
            TravelMode.car,
          ],
        ),
        width: 320,
        scale: 2.0,
      );

      expect(tester.takeException(), isNull);
    });
  });
}
