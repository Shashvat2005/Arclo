import 'package:car_tracker/core/navigation/route_preferences.dart';
import 'package:car_tracker/core/navigation/routing_capabilities.dart';
import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/screens/settings/widgets/navigation_section.dart';
import 'package:car_tracker/services/navigation/routing_settings_service.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

late RoutingSettingsService settings;

Future<void> pumpSettings(
  WidgetTester tester, {
  double scale = 1.0,
  double width = 390,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = Size(width * 3, 1400 * 3);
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
        body: SingleChildScrollView(
          child: NavigationSection(settings: settings),
        ),
      ),
    ),
  );

  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    settings = RoutingSettingsService.withStore(InMemorySettingsStore());
    await settings.load();
  });

  group('what a fresh installation gets', () {
    test('no routing provider, and no pointing at somebody else s server', () {
      // Silently defaulting to a public demo deployment would put every user
      // of this app onto a service that never agreed to carry the traffic.
      expect(settings.kind, RoutingProviderKind.none);
      expect(settings.endpoint, isEmpty);
      expect(settings.isConfigured, isFalse);
      expect(settings.problem, contains('No routing service'));
    });

    test('and the default preference is fastest, avoiding nothing', () {
      expect(settings.preferences.priority, RoutePriority.fastest);
      expect(settings.preferences.avoid, isEmpty);
    });
  });

  group('persistence', () {
    test('the provider and server survive a restart', () async {
      final store = InMemorySettingsStore();
      final first = RoutingSettingsService.withStore(store);
      await first.load();

      await first.setKind(RoutingProviderKind.valhalla);
      await first.setEndpoint('https://valhalla.example.com');

      final next = RoutingSettingsService.withStore(store);
      await next.load();

      expect(next.kind, RoutingProviderKind.valhalla);
      expect(next.endpoint, 'https://valhalla.example.com');
      expect(next.isConfigured, isTrue);
    });

    test('so do the preferences', () async {
      final store = InMemorySettingsStore();
      final first = RoutingSettingsService.withStore(store);
      await first.load();

      await first.setPriority(RoutePriority.shortest);
      await first.setAvoidance(RoadAvoidance.tolls, true);
      await first.setAvoidance(RoadAvoidance.ferries, true);
      await first.setAvoidance(RoadAvoidance.tolls, false);

      final next = RoutingSettingsService.withStore(store);
      await next.load();

      expect(next.preferences.priority, RoutePriority.shortest);
      expect(next.preferences.avoid, {RoadAvoidance.ferries});
    });

    test('a provider that needs a server says so until it has one', () async {
      await settings.setKind(RoutingProviderKind.valhalla);

      expect(settings.isConfigured, isFalse);
      expect(settings.problem, contains('server address'));

      await settings.setEndpoint('https://valhalla.example.com');
      expect(settings.problem, isNull);
    });

    test('the key is stored without being handed out', () async {
      await settings.setApiKey('secret');

      expect(settings.hasApiKey, isTrue);
      // Available to the provider factory, and to nothing in the UI.
      expect(settings.apiKey, 'secret');
    });
  });

  group('preferences are clamped to what the backend honours', () {
    const limited = RoutingCapabilities(
      travelModes: {TravelMode.car},
      priorities: {RoutePriority.fastest},
      avoidances: {RoadAvoidance.tolls},
    );

    test('an unsupported priority falls back rather than being sent', () async {
      await settings.setPriority(RoutePriority.economy);

      expect(
        settings.preferencesFor(limited).priority,
        RoutePriority.fastest,
      );
    });

    test('unsupported avoidances are dropped', () async {
      await settings.setAvoidance(RoadAvoidance.tolls, true);
      await settings.setAvoidance(RoadAvoidance.ferries, true);

      expect(settings.preferencesFor(limited).avoid, {RoadAvoidance.tolls});
    });

    test('a backend that does nothing offers nothing', () {
      const none = RoutingCapabilities.none;

      expect(none.supportsTransit, isFalse);
      expect(none.supportsAvoidTolls, isFalse);
      expect(none.supportsFastest, isFalse);
      expect(none.travelModes, isEmpty);
    });
  });

  group('the settings section', () {
    testWidgets('says routing is not set up, and that recording still is', (
      tester,
    ) async {
      await pumpSettings(tester);

      expect(find.text('Routing Provider'), findsOneWidget);
      expect(find.textContaining('No routing service is set up'), findsOneWidget);
      expect(
        find.textContaining('still records your drive'),
        findsOneWidget,
        reason: 'a missing router must not read as a broken app',
      );
    });

    testWidgets('choosing Valhalla asks for a server', (tester) async {
      await pumpSettings(tester);

      await tapAndSettle(tester, find.text('Routing Provider'));
      await tapAndSettle(tester, find.text('Valhalla').last);

      expect(settings.kind, RoutingProviderKind.valhalla);

      await pumpSettings(tester);
      expect(find.text('Server'), findsOneWidget);
      expect(
        find.textContaining('Required before routes'),
        findsOneWidget,
      );
    });

    testWidgets('the public demo server is offered with its warning', (
      tester,
    ) async {
      await settings.setKind(RoutingProviderKind.valhalla);
      await pumpSettings(tester);

      await tapAndSettle(tester, find.text('Server'));

      expect(find.text('Public demo server'), findsOneWidget);
      expect(find.textContaining('rate limited'), findsOneWidget);
      expect(
        find.textContaining('Run your own'),
        findsOneWidget,
        reason: 'it must never look like the intended configuration',
      );
    });

    testWidgets('only the avoidances Valhalla honours are shown', (
      tester,
    ) async {
      await settings.setKind(RoutingProviderKind.valhalla);
      await settings.setEndpoint('https://valhalla.example.com');
      await pumpSettings(tester);

      expect(find.text('Avoid toll roads'), findsOneWidget);
      expect(find.text('Avoid highways'), findsOneWidget);
      expect(find.text('Avoid ferries'), findsOneWidget);

      // Valhalla has no costing option that means this, and a switch that
      // silently did nothing would be worse than its absence.
      expect(find.text('Avoid unpaved roads'), findsNothing);
    });

    testWidgets('and only the priorities it has', (tester) async {
      await settings.setKind(RoutingProviderKind.valhalla);
      await settings.setEndpoint('https://valhalla.example.com');
      await pumpSettings(tester);

      await tapAndSettle(tester, find.text('Route Preference'));

      expect(find.text('Fastest'), findsWidgets);
      expect(find.text('Shortest'), findsOneWidget);
      expect(find.text('Economy'), findsOneWidget);

      // Valhalla has fastest and shortest and nothing between them.
      expect(find.text('Balanced'), findsNothing);
    });

    testWidgets('economy is labelled as the approximation it is', (
      tester,
    ) async {
      await settings.setKind(RoutingProviderKind.valhalla);
      await settings.setEndpoint('https://valhalla.example.com');
      await pumpSettings(tester);

      await tapAndSettle(tester, find.text('Route Preference'));

      expect(
        find.textContaining('no fuel model for your vehicle'),
        findsOneWidget,
      );
    });

    testWidgets('an avoidance can be switched on', (tester) async {
      await settings.setKind(RoutingProviderKind.valhalla);
      await settings.setEndpoint('https://valhalla.example.com');
      await pumpSettings(tester);

      await tapAndSettle(tester, find.text('Avoid toll roads'));

      expect(settings.preferences.avoid, contains(RoadAvoidance.tolls));
    });

    testWidgets('it says train routing is unavailable rather than hiding it', (
      tester,
    ) async {
      await settings.setKind(RoutingProviderKind.valhalla);
      await settings.setEndpoint('https://valhalla.example.com');
      await pumpSettings(tester);

      expect(
        find.textContaining('Train journeys are not available'),
        findsOneWidget,
      );
    });

    testWidgets('and that an offline map is not an offline router', (
      tester,
    ) async {
      await settings.setKind(RoutingProviderKind.valhalla);
      await settings.setEndpoint('https://valhalla.example.com');
      await pumpSettings(tester);

      expect(
        find.textContaining('not an offline routing graph'),
        findsOneWidget,
      );
    });

    for (final scale in [1.3, 2.0]) {
      testWidgets('no overflow at ${scale}x', (tester) async {
        await settings.setKind(RoutingProviderKind.valhalla);
        await settings.setEndpoint('https://valhalla.example.com');
        await pumpSettings(tester, scale: scale, width: 320);

        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('renders in dark mode', (tester) async {
      await settings.setKind(RoutingProviderKind.valhalla);
      await pumpSettings(tester, brightness: Brightness.dark);

      expect(tester.takeException(), isNull);
      expect(find.text('Routing Provider'), findsOneWidget);
    });
  });
}
