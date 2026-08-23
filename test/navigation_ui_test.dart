import 'package:car_tracker/core/navigation/geocoding_provider.dart';
import 'package:car_tracker/core/navigation/navigation_state.dart';
import 'package:car_tracker/core/navigation/route_preferences.dart';
import 'package:car_tracker/core/navigation/route_progress_matcher.dart';
import 'package:car_tracker/core/navigation/trip_type.dart';
import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/screens/home/navigation/navigation_card.dart';
import 'package:car_tracker/screens/home/navigation/navigation_format.dart';
import 'package:car_tracker/screens/home/navigation/navigation_search.dart';
import 'package:car_tracker/screens/home/navigation/route_preview_sheet.dart';
import 'package:car_tracker/screens/home/navigation/speed_limit_badge.dart';
import 'package:car_tracker/screens/trip_history/widgets/trip_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'support/route_fixtures.dart';

final _now = DateTime(2026, 1, 1, 19, 24);
final _line = straightLine(count: 21, spacing: 100);

/// A search backend the test drives.
class FakeGeocoding implements GeocodingProvider {
  FakeGeocoding({this.results = const [], this.failure});

  List<GeoPlace> results;
  GeocodingFailure? failure;
  final List<String> queries = [];

  @override
  String get name => 'Fake';

  @override
  bool get isConfigured => true;

  @override
  Future<List<GeoPlace>> search(String query, {LatLng? near}) async {
    queries.add(query);
    final problem = failure;
    if (problem != null) throw problem;
    return results;
  }

  @override
  Future<GeoPlace?> describe(LatLng point) async => null;

  @override
  void cancel() {}

  @override
  void dispose() {}
}

NavigationSession sessionNavigating({
  double toManeuver = 250,
  double remaining = 12400,
  double remainingDuration = 1080,
  double? speedLimit,
  NavigationPhase phase = NavigationPhase.navigating,
}) {
  final route = routeFrom(_line, stepCount: 2, speedLimit: speedLimit);

  return NavigationSession(
    phase: phase,
    destination: GeoPlace(title: 'DTU', coordinate: _line.last),
    routes: [route],
    plannedDistance: route.distance,
    plannedDuration: route.duration,
    progress: RouteProgress(
      snapped: _line[3],
      deviation: 4,
      travelled: 400,
      remainingDistance: remaining,
      remainingDuration: remainingDuration,
      stepIndex: 0,
      distanceToManeuver: toManeuver,
      nextManeuver: route.steps[1].maneuver,
      currentStep: route.steps.first,
    ),
  );
}

/// Every semantic label in the tree.
///
/// `find.byType(Semantics).first` picks whichever wrapper the framework
/// happened to insert outermost, which is usually not the one under test.
List<String> semanticLabels(WidgetTester tester) => [
  for (final widget in tester.widgetList<Semantics>(find.byType(Semantics)))
    if (widget.properties.label != null) widget.properties.label!,
];

/// The label that mentions [fragment], for asserting on one control's
/// announcement without depending on where it sits in the tree.
String labelContaining(WidgetTester tester, String fragment) {
  return semanticLabels(tester).firstWhere(
    (label) => label.contains(fragment),
    orElse: () => throw TestFailure(
      'No semantic label contains "$fragment". '
      'Labels found: ${semanticLabels(tester)}',
    ),
  );
}

Future<void> pump(
  WidgetTester tester,
  Widget child, {
  double scale = 1.0,
  double width = 390,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = Size(width * 3, 1000 * 3);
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
        body: MapContrastScope(
          child: Align(alignment: Alignment.bottomCenter, child: child),
        ),
      ),
    ),
  );

  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  group('how navigation writes numbers', () {
    test('distances round to something a driver can act on', () {
      expect(NavigationFormat.distance(8), '8 m');
      expect(NavigationFormat.distance(247), '250 m');
      expect(NavigationFormat.distance(950), '950 m');
      expect(NavigationFormat.distance(1240), '1.2 km');
      expect(NavigationFormat.distance(18400), '18 km');
      expect(NavigationFormat.distance(double.nan), '—');
    });

    test('durations read the way people say them', () {
      expect(NavigationFormat.duration(45), '45 s');
      expect(NavigationFormat.duration(1080), '18 min');
      expect(NavigationFormat.duration(3600), '1 h');
      expect(NavigationFormat.duration(5040), '1 h 24 min');
    });

    test('arrival is a clock time, not a countdown', () {
      expect(NavigationFormat.clock(DateTime(2026, 1, 1, 19, 42)), '7:42 PM');
      expect(NavigationFormat.clock(DateTime(2026, 1, 1, 0, 5)), '12:05 AM');
      expect(NavigationFormat.clock(DateTime(2026, 1, 1, 12, 0)), '12:00 PM');
    });

    test('speeds are km/h, from metres per second', () {
      expect(NavigationFormat.speedKmh(16.67), '60');
      expect(NavigationFormat.speedKmh(0), '0');
    });
  });

  group('the guidance card', () {
    testWidgets('leads with the turn and how far away it is', (tester) async {
      await pump(tester, NavigationCard(session: sessionNavigating(), now: _now));

      expect(find.text('Turn left'), findsOneWidget);
      expect(find.text('250 m'), findsOneWidget);
      expect(find.text('Step 1 Road'), findsOneWidget);
    });

    testWidgets('and shows the three journey figures', (tester) async {
      await pump(tester, NavigationCard(session: sessionNavigating(), now: _now));

      expect(find.text('18 min'), findsOneWidget);
      expect(find.text('12 km'), findsOneWidget);
      expect(find.text('7:42 PM'), findsOneWidget);
    });

    testWidgets('and none of the tracker statistics', (tester) async {
      await pump(tester, NavigationCard(session: sessionNavigating(), now: _now));

      // These belong to Tracker and Trip Details. On a guidance card they
      // would bury the one line the driver actually needs.
      for (final absent in const [
        'Max speed',
        'Average speed',
        'Elevation',
        'Altitude',
        'Accuracy',
        'Stops',
      ]) {
        expect(find.textContaining(absent), findsNothing, reason: absent);
      }
    });

    testWidgets('rerouting says so instead of showing a stale turn', (
      tester,
    ) async {
      await pump(
        tester,
        NavigationCard(
          session: sessionNavigating(phase: NavigationPhase.rerouting),
          now: _now,
        ),
      );

      expect(find.text('Recalculating route…'), findsOneWidget);
      expect(find.text('Turn left'), findsNothing);
    });

    testWidgets('arrival is announced', (tester) async {
      await pump(
        tester,
        NavigationCard(
          session: sessionNavigating(phase: NavigationPhase.arrived),
          now: _now,
        ),
      );

      expect(find.text('You have arrived'), findsOneWidget);
    });

    testWidgets('a screen reader hears the whole instruction', (tester) async {
      await pump(
        tester,
        NavigationCard(session: sessionNavigating(), now: _now),
      );

      final label = labelContaining(tester, 'Turn left in');

      expect(label, contains('Turn left in 250 m'));
      expect(label, contains('onto Step 1 Road'));
      expect(label, contains('18 min remaining'));
      expect(label, contains('arriving at 7:42 PM'));
    });

    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('no overflow at ${scale}x on a narrow phone', (tester) async {
        await pump(
          tester,
          NavigationCard(
            session: sessionNavigating(remainingDuration: 5040),
            now: _now,
            onStop: () {},
          ),
          scale: scale,
          width: 320,
        );

        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('renders in dark mode', (tester) async {
      await pump(
        tester,
        NavigationCard(session: sessionNavigating(), now: _now),
        brightness: Brightness.dark,
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Turn left'), findsOneWidget);
    });
  });

  group('the speed limit', () {
    testWidgets('is shown only when the data carried one', (tester) async {
      await pump(
        tester,
        const SpeedLimitBadge(currentSpeed: 18, speedLimit: 16.67),
      );

      expect(find.text('60'), findsOneWidget);
      expect(find.text('65'), findsOneWidget);
    });

    testWidgets('and is absent when nothing reported one', (tester) async {
      await pump(tester, const SpeedLimitBadge(currentSpeed: 18));

      // Never inferred from the road class, never carried over from the last
      // segment that had one. No data, no disc.
      expect(find.text('60'), findsNothing);
      expect(find.text('65'), findsOneWidget);
    });

    testWidgets('a screen reader hears both figures', (tester) async {
      await pump(
        tester,
        const SpeedLimitBadge(currentSpeed: 18, speedLimit: 16.67),
      );

      final label = labelContaining(tester, 'Speed limit');

      expect(label, contains('Speed limit 60 kilometres per hour'));
      expect(label, contains('Current speed 65'));
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('no overflow at ${scale}x', (tester) async {
        await pump(
          tester,
          const SpeedLimitBadge(currentSpeed: 18, speedLimit: 33.3),
          scale: scale,
          width: 320,
        );

        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the route preview', () {
    NavigationSession preview({int routes = 3}) {
      return NavigationSession(
        phase: NavigationPhase.routePreview,
        destination: GeoPlace(
          title: 'India Gate',
          subtitle: 'Kartavya Path, New Delhi',
          coordinate: _line.last,
        ),
        routes: [
          for (var i = 0; i < routes; i++)
            routeFrom(
              _line,
              stepCount: 2,
              duration: 1920.0 + i * 180,
              id: 'r$i',
              label: ['Fastest', 'Shorter', 'Balanced'][i],
            ),
        ],
      );
    }

    testWidgets('lists what each route costs', (tester) async {
      await pump(
        tester,
        RoutePreviewSheet(
          session: preview(),
          preferences: const RoutePreferences(),
          now: _now,
          onSelect: (_) {},
          onStart: () {},
          onCancel: () {},
        ),
      );

      expect(find.text('India Gate'), findsOneWidget);
      expect(find.text('32 min'), findsOneWidget);
      expect(find.text('35 min'), findsOneWidget);
      expect(find.text('38 min'), findsOneWidget);
      expect(find.text('Start Navigation'), findsOneWidget);
    });

    testWidgets('the preference summary is stated, not implied', (
      tester,
    ) async {
      await pump(
        tester,
        RoutePreviewSheet(
          session: preview(),
          preferences: const RoutePreferences(
            priority: RoutePriority.shortest,
            avoid: {RoadAvoidance.tolls},
          ),
          now: _now,
          onSelect: (_) {},
          onStart: () {},
          onCancel: () {},
        ),
      );

      expect(find.text('Shortest · avoiding tolls'), findsOneWidget);
    });

    testWidgets('choosing one reports the index', (tester) async {
      var chosen = -1;

      await pump(
        tester,
        RoutePreviewSheet(
          session: preview(),
          preferences: const RoutePreferences(),
          now: _now,
          onSelect: (index) => chosen = index,
          onStart: () {},
          onCancel: () {},
        ),
      );

      await tester.tap(find.text('35 min'));
      await tester.pump();

      expect(chosen, 1);
    });

    testWidgets('a single route needs no choice', (tester) async {
      await pump(
        tester,
        RoutePreviewSheet(
          session: preview(routes: 1),
          preferences: const RoutePreferences(),
          now: _now,
          onSelect: (_) {},
          onStart: () {},
          onCancel: () {},
        ),
      );

      expect(find.text('32 min'), findsOneWidget);
      expect(find.text('35 min'), findsNothing);
    });

    for (final scale in [1.3, 2.0]) {
      testWidgets('no overflow at ${scale}x', (tester) async {
        await pump(
          tester,
          RoutePreviewSheet(
            session: preview(),
            preferences: const RoutePreferences(
              avoid: {RoadAvoidance.tolls, RoadAvoidance.ferries},
            ),
            now: _now,
            onSelect: (_) {},
            onStart: () {},
            onCancel: () {},
          ),
          scale: scale,
          width: 320,
        );

        expect(tester.takeException(), isNull);
      });
    }
  });

  group('destination search', () {
    Future<void> pumpSearch(
      WidgetTester tester,
      FakeGeocoding geocoding, {
      double scale = 1.0,
      List<GeoPlace> recents = const [],
    }) async {
      tester.view.physicalSize = const Size(390 * 3, 900 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: scale,
            maxScaleFactor: scale,
            child: child!,
          ),
          home: NavigationSearchOverlay(
            geocoding: geocoding,
            recents: recents,
            onChooseOnMap: () {},
          ),
        ),
      );

      await tester.pump();
    }

    testWidgets('a coordinate resolves without any request', (tester) async {
      final geocoding = FakeGeocoding();
      await pumpSearch(tester, geocoding);

      await tester.enterText(find.byType(TextField), '28.6139, 77.2090');
      await tester.pump();

      expect(find.text('28.6139° N, 77.2090° E'), findsOneWidget);
      expect(
        geocoding.queries,
        isEmpty,
        reason: 'the string already said where it means',
      );
    });

    testWidgets('a place name is searched, after a pause', (tester) async {
      final geocoding = FakeGeocoding(
        results: [
          GeoPlace(
            title: 'India Gate',
            subtitle: 'New Delhi',
            coordinate: LatLng(28.6129, 77.2295),
            kind: PlaceKind.landmark,
          ),
        ],
      );
      await pumpSearch(tester, geocoding);

      await tester.enterText(find.byType(TextField), 'India Gate');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();

      // Twice: once in the field the user typed it into, once as the result.
      expect(find.text('India Gate'), findsNWidgets(2));
      expect(find.text('New Delhi'), findsOneWidget);
      expect(geocoding.queries, ['India Gate']);
    });

    testWidgets('typing does not fire a request per keystroke', (
      tester,
    ) async {
      final geocoding = FakeGeocoding();
      await pumpSearch(tester, geocoding);

      for (final partial in ['De', 'Del', 'Delh', 'Delhi']) {
        await tester.enterText(find.byType(TextField), partial);
        await tester.pump(const Duration(milliseconds: 80));
      }
      await tester.pump(const Duration(milliseconds: 400));

      expect(geocoding.queries, ['Delhi']);
    });

    testWidgets('a failed search explains itself and blames nobody', (
      tester,
    ) async {
      final geocoding = FakeGeocoding(
        failure: const GeocodingFailure(GeocodingProblem.offline),
      );
      await pumpSearch(tester, geocoding);

      await tester.enterText(find.byType(TextField), 'India Gate');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();

      expect(find.text('Search unavailable'), findsOneWidget);
      expect(find.textContaining('choose a destination on the map'),
          findsOneWidget);
    });

    testWidgets('choosing on the map is always offered', (tester) async {
      await pumpSearch(tester, FakeGeocoding());

      expect(find.text('Choose on map'), findsOneWidget);
    });

    testWidgets('recent destinations are offered before typing', (
      tester,
    ) async {
      await pumpSearch(
        tester,
        FakeGeocoding(),
        recents: [
          GeoPlace(title: 'Home', coordinate: LatLng(28.6, 77.2)),
        ],
      );

      expect(find.text('Recent'), findsOneWidget);
      expect(find.text('Home'), findsOneWidget);
    });

    for (final scale in [1.3, 2.0]) {
      testWidgets('no overflow at ${scale}x', (tester) async {
        await pumpSearch(
          tester,
          FakeGeocoding(
            results: [
              GeoPlace(
                title: 'Indira Gandhi International Airport',
                subtitle: 'New Delhi, Delhi, India',
                coordinate: LatLng(28.5562, 77.1000),
              ),
            ],
          ),
          scale: scale,
        );

        await tester.enterText(find.byType(TextField), 'Airport');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();

        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the collapsed search field', () {
    testWidgets('invites a destination when there is none', (tester) async {
      await pump(
        tester,
        NavigationSearchField(onTap: () {}),
      );

      expect(find.text('Search destination'), findsOneWidget);
    });

    testWidgets('and names the one that is set', (tester) async {
      await pump(
        tester,
        NavigationSearchField(
          onTap: () {},
          destination: GeoPlace(
            title: 'Connaught Place',
            coordinate: LatLng(28.63, 77.21),
          ),
          onClear: () {},
        ),
      );

      expect(find.text('Connaught Place'), findsOneWidget);
      expect(find.byTooltip('Clear destination'), findsOneWidget);
    });
  });

  group('navigation trips in the library', () {
    Trip tripOf({required TripType type}) => Trip(
      id: 1,
      name: 'Airport run',
      vehicleId: 1,
      createdAt: DateTime(2026, 1, 1, 9),
      startTime: DateTime(2026, 1, 1, 9),
      endTime: DateTime(2026, 1, 1, 10),
      startLatitude: 28.6,
      startLongitude: 77.2,
      totalDistance: 18400,
      totalDuration: 1920,
      type: type,
    );

    testWidgets('a navigation trip is badged NAV', (tester) async {
      await pump(tester, TripCard(trip: tripOf(type: TripType.navigation)));

      expect(find.text('NAV'), findsOneWidget);
    });

    testWidgets('an ordinary trip is not', (tester) async {
      await pump(tester, TripCard(trip: tripOf(type: TripType.tracking)));

      expect(find.text('NAV'), findsNothing);
    });

    testWidgets('and the badge is announced, not just drawn', (tester) async {
      await pump(tester, TripCard(trip: tripOf(type: TripType.navigation)));

      expect(
        labelContaining(tester, 'Airport run'),
        contains('navigation'),
      );
    });

    testWidgets('the badge does not overflow at 2.0x', (tester) async {
      await pump(
        tester,
        TripCard(trip: tripOf(type: TripType.navigation)),
        scale: 2.0,
        width: 320,
      );

      expect(tester.takeException(), isNull);
    });
  });
}
