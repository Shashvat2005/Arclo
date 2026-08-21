import 'package:car_tracker/enums/navigation_page.dart';
import 'package:car_tracker/providers/theme_provider.dart';
import 'package:car_tracker/screens/home/home_screen.dart';
import 'package:car_tracker/screens/main_navigation_screen.dart';
import 'package:car_tracker/screens/settings/settings_screen.dart';
import 'package:car_tracker/screens/trip_history/trip_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import 'support/stub_tile_cache.dart';
import 'support/test_database.dart';
import 'support/fake_platform_location.dart';

/// Advances a bounded number of frames.
///
/// pumpAndSettle is unusable on any screen holding the map: flutter_map keeps
/// retrying tile requests, so the frame queue never empties and the call times
/// out. A fixed budget is enough to finish the 500ms page transition and any
/// sheet animation.
Future<void> settle(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> pumpShell(WidgetTester tester) async {
  // Same provider main() installs; Settings reads the theme from it.
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => ThemeProvider(),
      child: const MaterialApp(home: MainNavigationScreen()),
    ),
  );
  await settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Lets a map actually build: the default provider now draws, and
  // flutter_map's tile cache asks path_provider for a directory.
  stubTileCache('tracking_navigation');

  late FakeGeolocator geolocator;

  setUpAll(() async {
    // Home reads its tracking settings from SQLite on the way up. This file
    // asserts nothing about the contents, so it points sqflite at the ffi
    // implementation and leaves the file alone — deleting it would race the
    // service tests, which run in their own isolate against the same path.
    await useIsolatedDatabase('tracking_navigation');

    stubCompassChannel();
  });

  setUp(() {
    geolocator = FakeGeolocator();
    GeolocatorPlatform.instance = geolocator;
  });

  tearDown(() async {
    await geolocator.close();
  });

  group('the shell cannot silently end a recording', () {
    // Home owns the GPS subscription for the whole app, so whether the shell
    // keeps it mounted is a correctness question, not a performance one.

    testWidgets('a plain page is destroyed when you swipe away from it', (
      tester,
    ) async {
      // Documents the hazard the fix addresses: this is the shell's own
      // PageView configuration, and it disposes the page you leave.
      final log = <String>[];
      final controller = PageController();

      await tester.pumpWidget(
        MaterialApp(
          home: PageView(
            controller: controller,
            physics: const ClampingScrollPhysics(),
            children: [
              _Page('home', log, keepAlive: false),
              _Page('trips', log, keepAlive: false),
            ],
          ),
        ),
      );

      log.clear();
      controller.jumpToPage(1);
      await tester.pumpAndSettle();

      expect(log, contains('dispose home'));
    });

    testWidgets('a page that asks to be kept alive survives the swipe', (
      tester,
    ) async {
      final log = <String>[];
      final controller = PageController();

      await tester.pumpWidget(
        MaterialApp(
          home: PageView(
            controller: controller,
            physics: const ClampingScrollPhysics(),
            children: [
              _Page('home', log, keepAlive: true),
              _Page('trips', log, keepAlive: true),
            ],
          ),
        ),
      );

      log.clear();
      controller.jumpToPage(1);
      await tester.pumpAndSettle();

      expect(log, isNot(contains('dispose home')));
    });

    testWidgets('Home is the same live State after visiting every tab', (
      tester,
    ) async {
      await pumpShell(tester);

      final home = tester.state(find.byType(HomeScreen));

      for (final page in [NavigationPage.trips, NavigationPage.settings]) {
        MainNavigationScope.maybeOf(
          tester.element(find.byType(HomeScreen, skipOffstage: false)),
        )?.goTo(page);
        await settle(tester);
      }

      // Same object, not a rebuilt replacement: the location subscription and
      // the in-progress route live on this State.
      expect(find.byType(HomeScreen, skipOffstage: false), findsOneWidget);
      expect(
        identical(
          tester.state(find.byType(HomeScreen, skipOffstage: false)),
          home,
        ),
        isTrue,
        reason: 'Home was disposed and rebuilt, which ends an active trip',
      );
      expect(home.mounted, isTrue);
    });

    testWidgets('the other tabs still work', (tester) async {
      await pumpShell(tester);

      final scope = MainNavigationScope.maybeOf(
        tester.element(find.byType(HomeScreen)),
      );

      scope!.goTo(NavigationPage.trips);
      await settle(tester);
      expect(find.byType(TripHistoryScreen), findsOneWidget);

      scope.goTo(NavigationPage.settings);
      await settle(tester);
      expect(find.byType(SettingsScreen), findsOneWidget);

      scope.goTo(NavigationPage.home);
      await settle(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('there is exactly one navigation shell', (tester) async {
      await pumpShell(tester);

      expect(find.byType(MainNavigationScreen), findsOneWidget);

      MainNavigationScope.maybeOf(
        tester.element(find.byType(HomeScreen)),
      )!.goTo(NavigationPage.trips);
      await settle(tester);

      expect(find.byType(MainNavigationScreen), findsOneWidget);
      expect(find.byType(HomeScreen, skipOffstage: false), findsOneWidget);
    });
  });

  group('the shell page order', () {
    test('matches the enum declaration order', () {
      // An extension used to define the reverse order under the same name.
      // Compass joined the shell in 2C, between Home and Trips.
      expect(NavigationPage.home.index, 0);
      expect(NavigationPage.compass.index, 1);
      expect(NavigationPage.trips.index, 2);
      expect(NavigationPage.settings.index, 3);
      expect(NavigationPage.values, [
        NavigationPage.home,
        NavigationPage.compass,
        NavigationPage.trips,
        NavigationPage.settings,
      ]);
    });
  });
}

/// A page that records its own lifecycle, optionally asking to be kept alive.
class _Page extends StatefulWidget {
  const _Page(this.name, this.log, {required this.keepAlive});

  final String name;
  final List<String> log;
  final bool keepAlive;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.keepAlive;

  @override
  void dispose() {
    widget.log.add('dispose ${widget.name}');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Center(child: Text(widget.name));
  }
}
