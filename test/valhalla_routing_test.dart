import 'dart:convert';

import 'package:car_tracker/core/navigation/polyline_codec.dart';
import 'package:car_tracker/core/navigation/route_models.dart';
import 'package:car_tracker/core/navigation/route_preferences.dart';
import 'package:car_tracker/core/navigation/routing_provider.dart';
import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/services/navigation/valhalla_routing_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

/// A Valhalla response, shaped exactly as the server sends one.
String valhallaBody({
  double lengthKm = 12.4,
  double timeSeconds = 1080,
  List<Map<String, Object?>>? maneuvers,
  List<Map<String, Object?>>? alternates,
}) {
  // Two hundred metres east, encoded at Valhalla's precision of 6.
  const shape = '_p~iF~ps|U_ulLnnqC_mqNvxq`@';

  Map<String, Object?> trip(double km, double seconds) => {
    'legs': [
      {
        'shape': shape,
        'maneuvers':
            maneuvers ??
            [
              {
                'type': 1,
                'instruction': 'Head east on Kartavya Path.',
                'street_names': ['Kartavya Path'],
                'length': km / 2,
                'time': seconds / 2,
                'begin_shape_index': 0,
                'end_shape_index': 1,
                'begin_heading': 90,
              },
              {
                'type': 15,
                'instruction': 'Turn left onto University Road.',
                'street_names': ['University Road'],
                'length': km / 2,
                'time': seconds / 2,
                'begin_shape_index': 1,
                'end_shape_index': 2,
              },
              {
                'type': 4,
                'instruction': 'You have arrived at your destination.',
                'length': 0,
                'time': 0,
                'begin_shape_index': 2,
                'end_shape_index': 2,
              },
            ],
        'summary': {'length': km, 'time': seconds},
      },
    ],
    'summary': {'length': km, 'time': seconds},
  };

  return jsonEncode({
    'trip': trip(lengthKm, timeSeconds),
    if (alternates != null) 'alternates': alternates,
  });
}

final delhi = LatLng(28.6139, 77.2090);
final dtu = LatLng(28.7501, 77.1177);

RouteRequest requestFor({
  TravelMode mode = TravelMode.car,
  RoutePreferences preferences = const RoutePreferences(),
  bool alternatives = false,
}) => RouteRequest(
  origin: delhi,
  destination: dtu,
  travelMode: mode,
  preferences: preferences,
  alternatives: alternatives,
);

ValhallaRoutingProvider providerReturning(
  String body, {
  int status = 200,
  void Function(http.Request)? onRequest,
}) {
  return ValhallaRoutingProvider(
    endpoint: 'https://valhalla.test',
    client: MockClient((request) async {
      onRequest?.call(request);
      return http.Response(body, status);
    }),
  );
}

void main() {
  group('encoded polyline', () {
    test('round-trips a known Valhalla shape', () {
      final points = PolylineCodec.decode(
        '_p~iF~ps|U_ulLnnqC_mqNvxq`@',
        precision: 5,
      );

      // The canonical example from the polyline specification.
      expect(points, hasLength(3));
      expect(points.first.latitude, closeTo(38.5, 0.01));
      expect(points.first.longitude, closeTo(-120.2, 0.01));
      expect(points.last.latitude, closeTo(43.252, 0.01));
    });

    test('precision changes everything', () {
      const encoded = '_p~iF~ps|U';

      final five = PolylineCodec.decode(encoded, precision: 5).first;
      final six = PolylineCodec.decode(encoded, precision: 6).first;

      // Decoding Valhalla's six-place shape as five would put the route ten
      // times too far from the equator.
      expect(five.latitude, closeTo(six.latitude * 10, 0.01));
    });

    test('an empty or truncated shape yields what it can, never an error', () {
      expect(PolylineCodec.decode(''), isEmpty);
      expect(PolylineCodec.decode('_p~iF~ps|U_ulL'), hasLength(1));
    });
  });

  group('reading a Valhalla answer', () {
    test('distance and duration come back in our units', () async {
      final provider = providerReturning(
        valhallaBody(lengthKm: 12.4, timeSeconds: 1080),
      );

      final result = await provider.calculateRoute(requestFor());

      // Valhalla speaks kilometres; the app speaks metres everywhere.
      expect(result.best.distance, closeTo(12400, 1));
      expect(result.best.duration, closeTo(1080, 1));
    });

    test('geometry is decoded at Valhalla precision', () async {
      final provider = providerReturning(valhallaBody());
      final result = await provider.calculateRoute(requestFor());

      expect(result.best.geometry.length, greaterThanOrEqualTo(2));
    });

    test('maneuvers become instructions the UI can draw', () async {
      final provider = providerReturning(valhallaBody());
      final result = await provider.calculateRoute(requestFor());

      final maneuvers = result.best.maneuvers;
      expect(maneuvers, hasLength(3));

      expect(maneuvers[0].type, ManeuverType.depart);
      expect(maneuvers[1].type, ManeuverType.turn);
      expect(maneuvers[1].modifier, ManeuverModifier.left);
      expect(maneuvers[1].streetName, 'University Road');
      expect(maneuvers[1].shortInstruction, 'Turn left');
      expect(maneuvers[2].type, ManeuverType.destination);
      expect(maneuvers[2].shortInstruction, 'Arrive');
    });

    test('a roundabout says which exit', () async {
      final provider = providerReturning(
        valhallaBody(
          maneuvers: [
            {
              'type': 26,
              'instruction': 'Enter the roundabout and take the 2nd exit.',
              'roundabout_exit_count': 2,
              'length': 0.1,
              'time': 20,
              'begin_shape_index': 0,
              'end_shape_index': 1,
            },
          ],
        ),
      );

      final result = await provider.calculateRoute(requestFor());
      final maneuver = result.best.maneuvers.single;

      expect(maneuver.type, ManeuverType.roundabout);
      expect(maneuver.roundaboutExit, 2);
      expect(maneuver.shortInstruction, 'Take exit 2');
    });

    test('a speed limit is read only when the server sent one', () async {
      final withLimit = providerReturning(
        valhallaBody(
          maneuvers: [
            {
              'type': 1,
              'instruction': 'Head east.',
              'length': 1.0,
              'time': 60,
              'speed_limit': 60,
              'begin_shape_index': 0,
              'end_shape_index': 2,
            },
          ],
        ),
      );

      final result = await withLimit.calculateRoute(requestFor());
      // 60 km/h in metres per second, which is what the app measures speed in.
      expect(result.best.steps.single.speedLimit, closeTo(16.67, 0.05));
      expect(result.best.hasSpeedLimits, isTrue);

      final without = providerReturning(valhallaBody());
      final plain = await without.calculateRoute(requestFor());

      // Never invented. No limit means no badge.
      expect(plain.best.hasSpeedLimits, isFalse);
    });

    test('alternatives are labelled by how they differ', () async {
      final provider = providerReturning(
        valhallaBody(
          lengthKm: 18.4,
          timeSeconds: 1920,
          alternates: [
            {
              'trip': {
                'legs': [
                  {
                    'shape': '_p~iF~ps|U_ulLnnqC',
                    'maneuvers': [
                      {
                        'type': 1,
                        'instruction': 'Head east.',
                        'length': 17.1,
                        'time': 2280,
                        'begin_shape_index': 0,
                        'end_shape_index': 1,
                      },
                    ],
                    'summary': {'length': 17.1, 'time': 2280},
                  },
                ],
                'summary': {'length': 17.1, 'time': 2280},
              },
            },
          ],
        ),
      );

      final result = await provider.calculateAlternatives(
        requestFor(alternatives: true),
      );

      expect(result.routes, hasLength(2));
      expect(result.hasAlternatives, isTrue);
      expect(result.routes[0].label, 'Fastest');
      expect(result.routes[1].label, 'Shorter');
    });

    test('the best route is the first one', () async {
      final provider = providerReturning(valhallaBody());
      final result = await provider.calculateRoute(requestFor());

      expect(result.best, same(result.routes.first));
      expect(result.routes.single.label, 'Fastest');
    });
  });

  group('what gets sent to the server', () {
    late ValhallaRoutingProvider provider;

    setUp(() => provider = providerReturning(valhallaBody()));

    test('travel modes become costings', () {
      expect(provider.body(requestFor(), alternates: 0)['costing'], 'auto');
      expect(
        provider.body(
          requestFor(mode: TravelMode.walking),
          alternates: 0,
        )['costing'],
        'pedestrian',
      );
      expect(
        provider.body(
          requestFor(mode: TravelMode.cycling),
          alternates: 0,
        )['costing'],
        'bicycle',
      );
    });

    test('avoidances reach the costing options', () {
      final body = provider.body(
        requestFor(
          preferences: const RoutePreferences(
            avoid: {RoadAvoidance.tolls, RoadAvoidance.highways},
          ),
        ),
        alternates: 0,
      );

      final options =
          (body['costing_options'] as Map)['auto'] as Map<String, Object?>;

      expect(options['use_tolls'], 0);
      expect(options['use_highways'], 0);
      expect(options.containsKey('use_ferry'), isFalse);
    });

    test('shortest is a flag, fastest is the absence of one', () {
      final shortest = provider.body(
        requestFor(
          preferences: const RoutePreferences(priority: RoutePriority.shortest),
        ),
        alternates: 0,
      );
      expect(
        ((shortest['costing_options'] as Map)['auto'] as Map)['shortest'],
        isTrue,
      );

      final fastest = provider.body(requestFor(), alternates: 0);
      expect(fastest.containsKey('costing_options'), isFalse);
    });

    test('economy is a documented preference, not a fuel model', () {
      final body = provider.body(
        requestFor(
          preferences: const RoutePreferences(priority: RoutePriority.economy),
        ),
        alternates: 0,
      );

      final options =
          (body['costing_options'] as Map)['auto'] as Map<String, Object?>;

      // Steadier, toll-free roads. No consumption figure is computed anywhere,
      // and the label says as much.
      expect(options['use_highways'], 0.3);
      expect(options['use_tolls'], 0);
      expect(
        RoutePriority.economy.description,
        contains('no fuel model'),
      );
    });

    test('an unsupported preference is dropped rather than sent', () {
      final body = provider.body(
        requestFor(
          preferences: const RoutePreferences(
            priority: RoutePriority.balanced,
            avoid: {RoadAvoidance.unpaved},
          ),
        ),
        alternates: 0,
      );

      // Valhalla has no balanced mode and no unpaved option; sending either
      // would be a control that silently does nothing.
      expect(body.containsKey('costing_options'), isFalse);
    });

    test('alternatives are only requested when asked for', () {
      expect(
        provider.body(requestFor(), alternates: 0).containsKey('alternates'),
        isFalse,
      );
      expect(provider.body(requestFor(), alternates: 2)['alternates'], 2);
    });

    test('the origin and destination go in the right order', () {
      final locations = provider.body(requestFor(), alternates: 0)['locations']
          as List;

      expect((locations.first as Map)['lat'], closeTo(28.6139, 0.0001));
      expect((locations.last as Map)['lat'], closeTo(28.7501, 0.0001));
    });
  });

  group('travel modes this backend will not attempt', () {
    test('train is refused rather than routed along roads', () async {
      final provider = providerReturning(valhallaBody());

      // The failure mode this prevents: a detailed, confident, entirely wrong
      // set of driving directions presented as a train journey.
      await expectLater(
        provider.calculateRoute(requestFor(mode: TravelMode.train)),
        throwsA(
          isA<RoutingFailure>().having(
            (e) => e.problem,
            'problem',
            RoutingProblem.travelModeUnsupported,
          ),
        ),
      );

      expect(provider.capabilities.supportsTransit, isFalse);
      expect(
        provider.capabilities.supportsTravelMode(TravelMode.car),
        isTrue,
      );
    });
  });

  group('when the server misbehaves', () {
    Future<RoutingProblem> problemFrom(
      String body, {
      int status = 200,
    }) async {
      final provider = providerReturning(body, status: status);
      try {
        await provider.calculateRoute(requestFor());
        fail('should have thrown');
      } on RoutingFailure catch (e) {
        return e.problem;
      }
    }

    test('rate limiting is named, and is worth retrying', () async {
      final problem = await problemFrom('{}', status: 429);

      expect(problem, RoutingProblem.rateLimited);
      expect(problem.isRetryable, isTrue);
    });

    test('a server error is not blamed on the user', () async {
      expect(
        await problemFrom('boom', status: 503),
        RoutingProblem.serverUnavailable,
      );
    });

    test('no route is not a server failure, and not worth retrying', () async {
      final problem = await problemFrom(
        jsonEncode({'error_code': 442, 'error': 'No path could be found'}),
        status: 400,
      );

      expect(problem, RoutingProblem.noRouteFound);
      expect(problem.isRetryable, isFalse);
    });

    test('an unreachable destination says so', () async {
      expect(
        await problemFrom(
          jsonEncode({'error_code': 444}),
          status: 400,
        ),
        RoutingProblem.destinationUnreachable,
      );
    });

    test('nonsense is malformed, not a crash', () async {
      expect(await problemFrom('<html>oops</html>'), RoutingProblem.malformedResponse);
      expect(await problemFrom('[]'), RoutingProblem.malformedResponse);
    });

    test('a trip with no legs is no route, not an empty success', () async {
      expect(
        await problemFrom(jsonEncode({'trip': {'legs': []}})),
        RoutingProblem.noRouteFound,
      );
    });

    test('a timeout is a timeout', () async {
      final provider = ValhallaRoutingProvider(
        endpoint: 'https://valhalla.test',
        timeout: const Duration(milliseconds: 20),
        client: MockClient((_) async {
          await Future<void>.delayed(const Duration(seconds: 2));
          return http.Response(valhallaBody(), 200);
        }),
      );

      await expectLater(
        provider.calculateRoute(requestFor()),
        throwsA(
          isA<RoutingFailure>().having(
            (e) => e.problem,
            'problem',
            RoutingProblem.timedOut,
          ),
        ),
      );
    });

    test('an unconfigured provider says so before opening a socket', () async {
      final provider = ValhallaRoutingProvider(endpoint: '   ');

      expect(provider.isConfigured, isFalse);
      await expectLater(
        provider.calculateRoute(requestFor()),
        throwsA(
          isA<RoutingFailure>().having(
            (e) => e.problem,
            'problem',
            RoutingProblem.notConfigured,
          ),
        ),
      );
    });

    test('a cancelled request never delivers its answer', () async {
      late ValhallaRoutingProvider provider;

      provider = ValhallaRoutingProvider(
        endpoint: 'https://valhalla.test',
        client: MockClient((_) async {
          // The user changes destination while this is in flight.
          provider.cancel();
          return http.Response(valhallaBody(), 200);
        }),
      );

      await expectLater(
        provider.calculateRoute(requestFor()),
        throwsA(
          isA<RoutingFailure>().having(
            (e) => e.problem,
            'problem',
            RoutingProblem.cancelled,
          ),
        ),
      );
    });
  });

  group('the key never leaks', () {
    test('it is not in the failure detail', () async {
      final provider = ValhallaRoutingProvider(
        endpoint: 'https://valhalla.test',
        apiKey: 'super-secret-key',
        client: MockClient((_) async => http.Response('nope', 500)),
      );

      try {
        await provider.calculateRoute(requestFor());
        fail('should have thrown');
      } on RoutingFailure catch (e) {
        expect(e.toString(), isNot(contains('super-secret-key')));
        expect(e.message, isNot(contains('super-secret-key')));
      }
    });

    test('but it does reach the server', () async {
      Uri? seen;

      final provider = ValhallaRoutingProvider(
        endpoint: 'https://valhalla.test',
        apiKey: 'abc123',
        client: MockClient((request) async {
          seen = request.url;
          return http.Response(valhallaBody(), 200);
        }),
      );

      await provider.calculateRoute(requestFor());
      expect(seen!.queryParameters['api_key'], 'abc123');
    });
  });
}
