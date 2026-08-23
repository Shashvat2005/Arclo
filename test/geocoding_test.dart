import 'dart:convert';

import 'package:car_tracker/core/navigation/geocoding_provider.dart';
import 'package:car_tracker/services/navigation/maptiler_geocoding_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

String geocodingBody(List<Map<String, Object?>> features) =>
    jsonEncode({'type': 'FeatureCollection', 'features': features});

Map<String, Object?> feature({
  required String text,
  required double lon,
  required double lat,
  String? placeName,
  List<String> types = const ['poi'],
}) => {
  'text': text,
  'place_name': placeName ?? text,
  'center': [lon, lat],
  'place_type': types,
};

MapTilerGeocodingProvider providerReturning(
  String body, {
  int status = 200,
  void Function(Uri)? onRequest,
}) => MapTilerGeocodingProvider(
  apiKey: 'test-key',
  client: MockClient((request) async {
    onRequest?.call(request.url);
    return http.Response(body, status);
  }),
);

void main() {
  group('searching for a place', () {
    test('results carry a title, a subtitle and a coordinate', () async {
      final provider = providerReturning(
        geocodingBody([
          feature(
            text: 'India Gate',
            placeName: 'India Gate, Kartavya Path, New Delhi',
            lon: 77.2295,
            lat: 28.6129,
          ),
        ]),
      );

      final places = await provider.search('India Gate');

      expect(places, hasLength(1));
      expect(places.single.title, 'India Gate');
      expect(places.single.subtitle, 'Kartavya Path, New Delhi');
      expect(places.single.coordinate.latitude, closeTo(28.6129, 0.0001));
      expect(places.single.coordinate.longitude, closeTo(77.2295, 0.0001));
    });

    test('GeoJSON is longitude-first and we are not', () async {
      // The failure this guards: reading `center` in the app's own order puts
      // every result in the wrong hemisphere, and the only symptom is that
      // search "gives bad results".
      final provider = providerReturning(
        geocodingBody([feature(text: 'Jakarta', lon: 106.8272, lat: -6.1754)]),
      );

      final place = (await provider.search('Jakarta')).single;

      expect(place.coordinate.latitude, closeTo(-6.1754, 0.0001));
      expect(place.coordinate.longitude, closeTo(106.8272, 0.0001));
    });

    test('place types become categories the list can show', () async {
      final provider = providerReturning(
        geocodingBody([
          feature(text: 'A', lon: 1, lat: 1, types: ['address']),
          feature(text: 'B', lon: 2, lat: 2, types: ['street']),
          feature(text: 'C', lon: 3, lat: 3, types: ['municipality']),
          feature(text: 'D', lon: 4, lat: 4, types: ['country']),
          feature(text: 'E', lon: 5, lat: 5, types: ['galaxy']),
        ]),
      );

      final kinds = (await provider.search('x')).map((p) => p.kind).toList();

      expect(kinds, [
        PlaceKind.address,
        PlaceKind.street,
        PlaceKind.city,
        PlaceKind.country,
        PlaceKind.other,
      ]);
    });

    test('proximity biases towards the vehicle, longitude first', () async {
      Uri? seen;
      final provider = providerReturning(
        geocodingBody([feature(text: 'Station Road', lon: 77.2, lat: 28.6)]),
        onRequest: (url) => seen = url,
      );

      await provider.search('Station Road', near: LatLng(28.6139, 77.2090));

      expect(seen!.queryParameters['proximity'], '77.209,28.6139');
    });

    test('a result with a broken coordinate is skipped, not returned', () async {
      final provider = providerReturning(
        geocodingBody([
          {'text': 'Nowhere', 'center': [], 'place_type': []},
          {'text': 'Off world', 'center': [77.2, 200.0]},
          feature(text: 'Real place', lon: 77.2, lat: 28.6),
        ]),
      );

      final places = await provider.search('x');

      expect(places, hasLength(1));
      expect(places.single.title, 'Real place');
    });
  });

  group('coordinates never reach the network', () {
    test('a typed coordinate is answered locally', () async {
      var requests = 0;

      final provider = MapTilerGeocodingProvider(
        apiKey: 'test-key',
        client: MockClient((_) async {
          requests++;
          return http.Response(geocodingBody([]), 200);
        }),
      );

      final places = await provider.search('28.6139, 77.2090');

      expect(requests, 0, reason: 'the string already said where it means');
      expect(places.single.kind, PlaceKind.coordinate);
      expect(places.single.title, '28.6139° N, 77.2090° E');
      expect(places.single.coordinate.latitude, closeTo(28.6139, 0.0001));
    });

    test('and it works with no key at all', () async {
      final provider = MapTilerGeocodingProvider(apiKey: '');

      expect(provider.isConfigured, isFalse);

      // Someone with no MapTiler account can still navigate to a coordinate.
      final places = await provider.search('-6.1754 106.8272');
      expect(places.single.coordinate.latitude, closeTo(-6.1754, 0.0001));
    });

    test('a place name without a key is refused, clearly', () async {
      final provider = MapTilerGeocodingProvider(apiKey: '');

      await expectLater(
        provider.search('India Gate'),
        throwsA(
          isA<GeocodingFailure>().having(
            (e) => e.problem,
            'problem',
            GeocodingProblem.notConfigured,
          ),
        ),
      );
    });
  });

  group('when search fails', () {
    Future<GeocodingProblem> problemFrom(String body, {int status = 200}) async {
      final provider = providerReturning(body, status: status);
      try {
        await provider.search('somewhere');
        fail('should have thrown');
      } on GeocodingFailure catch (e) {
        return e.problem;
      }
    }

    test('nothing found is not an error the user caused', () async {
      final problem = await problemFrom(geocodingBody([]));

      expect(problem, GeocodingProblem.noResults);
      expect(problem.isRetryable, isFalse);
    });

    test('a rejected key says what to do about it', () async {
      expect(
        await problemFrom('{}', status: 403),
        GeocodingProblem.notConfigured,
      );
    });

    test('rate limiting is named and retryable', () async {
      final problem = await problemFrom('{}', status: 429);

      expect(problem, GeocodingProblem.rateLimited);
      expect(problem.isRetryable, isTrue);
    });

    test('nonsense is malformed, not a crash', () async {
      expect(
        await problemFrom('<html>'),
        GeocodingProblem.malformedResponse,
      );
      expect(await problemFrom('[]'), GeocodingProblem.malformedResponse);
    });

    test('a timeout is a timeout', () async {
      final provider = MapTilerGeocodingProvider(
        apiKey: 'k',
        timeout: const Duration(milliseconds: 20),
        client: MockClient((_) async {
          await Future<void>.delayed(const Duration(seconds: 2));
          return http.Response(geocodingBody([]), 200);
        }),
      );

      await expectLater(
        provider.search('x'),
        throwsA(
          isA<GeocodingFailure>().having(
            (e) => e.problem,
            'problem',
            GeocodingProblem.timedOut,
          ),
        ),
      );
    });

    test('the key is never in a failure message', () async {
      final provider = MapTilerGeocodingProvider(
        apiKey: 'super-secret-key',
        client: MockClient((_) async => http.Response('nope', 500)),
      );

      try {
        await provider.search('x');
        fail('should have thrown');
      } on GeocodingFailure catch (e) {
        expect(e.toString(), isNot(contains('super-secret-key')));
        expect(e.message, isNot(contains('super-secret-key')));
      }
    });
  });

  group('naming a point the user tapped', () {
    test('a reverse lookup gives the destination a name', () async {
      final provider = providerReturning(
        geocodingBody([
          feature(
            text: 'Connaught Place',
            placeName: 'Connaught Place, New Delhi',
            lon: 77.2167,
            lat: 28.6315,
          ),
        ]),
      );

      final place = await provider.describe(LatLng(28.6315, 77.2167));
      expect(place!.title, 'Connaught Place');
    });

    test('but a nameless point is still a destination', () async {
      final provider = providerReturning(geocodingBody([]));

      // Decoration only — no name must never mean no route.
      expect(await provider.describe(LatLng(28.6, 77.2)), isNull);
    });

    test('and with no key it simply says nothing', () async {
      final provider = MapTilerGeocodingProvider(apiKey: '');
      expect(await provider.describe(LatLng(28.6, 77.2)), isNull);
    });
  });
}
