import 'dart:async';
import 'dart:convert';

import 'package:car_tracker/core/navigation/coordinate_parser.dart';
import 'package:car_tracker/core/navigation/geocoding_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// Searches for places through MapTiler's geocoding service.
///
/// Uses the MapTiler key the user has already given the app for tiles. There
/// is deliberately no second key setting: one account, one key, entered once
/// — asking again for the same string is how a user ends up with two and no
/// idea which is which.
///
/// The key is never logged, never put in a failure message and never shown in
/// full anywhere in the UI.
class MapTilerGeocodingProvider implements GeocodingProvider {
  MapTilerGeocodingProvider({
    required this.apiKey,
    http.Client? client,
    this.timeout = const Duration(seconds: 12),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  /// Read from the map settings; see [NavigationServices].
  final String apiKey;

  final Duration timeout;

  final http.Client _client;
  final bool _ownsClient;

  int _generation = 0;

  static const String host = 'api.maptiler.com';

  @override
  String get name => 'MapTiler';

  @override
  bool get isConfigured => apiKey.trim().isNotEmpty;

  @override
  void cancel() => _generation++;

  @override
  void dispose() {
    cancel();
    if (_ownsClient) _client.close();
  }

  @override
  Future<List<GeoPlace>> search(String query, {LatLng? near}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    // Answered here, before any request. Somebody who pasted a coordinate
    // already told us exactly where they mean, and a round trip could only
    // reinterpret it.
    final coordinate = CoordinateParser.parse(trimmed);
    if (coordinate != null) {
      return [
        GeoPlace(
          title: CoordinateParser.format(coordinate),
          subtitle: 'Coordinates',
          coordinate: coordinate,
          kind: PlaceKind.coordinate,
        ),
      ];
    }

    if (!isConfigured) {
      throw const GeocodingFailure(GeocodingProblem.notConfigured);
    }

    final body = await _get(
      Uri.https(host, '/geocoding/${Uri.encodeComponent(trimmed)}.json', {
        'key': apiKey.trim(),
        'limit': '8',
        if (near != null)
          // MapTiler wants longitude first here, which is the GeoJSON
          // convention and the opposite of how the app writes coordinates
          // everywhere else. Worth the comment: getting it backwards biases
          // results towards a point in the wrong hemisphere and the symptom
          // is merely "bad results".
          'proximity': '${near.longitude},${near.latitude}',
      }),
    );

    final places = _placesFrom(body);
    if (places.isEmpty) {
      throw const GeocodingFailure(GeocodingProblem.noResults);
    }

    return places;
  }

  @override
  Future<GeoPlace?> describe(LatLng point) async {
    if (!isConfigured) return null;

    try {
      final body = await _get(
        Uri.https(
          host,
          '/geocoding/${point.longitude},${point.latitude}.json',
          {'key': apiKey.trim(), 'limit': '1'},
        ),
      );

      return _placesFrom(body).firstOrNull;
    } on GeocodingFailure {
      // Decoration. A destination dropped on a field is a perfectly good
      // destination whether or not anyone can name it.
      return null;
    }
  }

  Future<String> _get(Uri url) async {
    final generation = _generation;

    final http.Response response;
    try {
      response = await _client.get(url).timeout(timeout);
    } on TimeoutException {
      throw const GeocodingFailure(GeocodingProblem.timedOut);
    } catch (e) {
      // Deliberately not the URL: it carries the key.
      throw GeocodingFailure(
        GeocodingProblem.serverUnavailable,
        e.runtimeType.toString(),
      );
    }

    if (generation != _generation) return '{"features":[]}';

    if (response.statusCode == 429) {
      throw const GeocodingFailure(GeocodingProblem.rateLimited);
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const GeocodingFailure(GeocodingProblem.notConfigured);
    }
    if (response.statusCode != 200) {
      throw GeocodingFailure(
        GeocodingProblem.serverUnavailable,
        'HTTP ${response.statusCode}',
      );
    }

    return response.body;
  }

  /// Turns a GeoJSON feature collection into places.
  @visibleForTesting
  List<GeoPlace> placesFrom(String body) => _placesFrom(body);

  List<GeoPlace> _placesFrom(String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw const GeocodingFailure(GeocodingProblem.malformedResponse);
    }

    if (decoded is! Map<String, Object?>) {
      throw const GeocodingFailure(GeocodingProblem.malformedResponse);
    }

    final features = decoded['features'];
    if (features is! List) {
      throw const GeocodingFailure(GeocodingProblem.malformedResponse);
    }

    final places = <GeoPlace>[];

    for (final feature in features) {
      if (feature is! Map<String, Object?>) continue;

      final centre = _centreOf(feature);
      if (centre == null) continue;

      final title = (feature['text'] ?? feature['place_name'] ?? '')
          .toString()
          .trim();
      if (title.isEmpty) continue;

      places.add(
        GeoPlace(
          title: title,
          subtitle: _subtitleOf(feature, title),
          coordinate: centre,
          kind: _kindOf(feature),
        ),
      );
    }

    return places;
  }

  /// GeoJSON is longitude-first. Everything above this line is not.
  LatLng? _centreOf(Map<String, Object?> feature) {
    final centre = feature['center'];
    if (centre is! List || centre.length < 2) return null;

    final longitude = _asDouble(centre[0]);
    final latitude = _asDouble(centre[1]);

    if (longitude == null || latitude == null) return null;
    if (latitude < -90 || latitude > 90) return null;
    if (longitude < -180 || longitude > 180) return null;

    return LatLng(latitude, longitude);
  }

  /// The rest of the address, with the title removed from the front of it.
  String _subtitleOf(Map<String, Object?> feature, String title) {
    final full = (feature['place_name'] ?? '').toString().trim();
    if (full.isEmpty) return '';

    if (full.startsWith('$title, ')) {
      return full.substring(title.length + 2);
    }
    return full == title ? '' : full;
  }

  PlaceKind _kindOf(Map<String, Object?> feature) {
    final types = feature['place_type'];
    final first = types is List && types.isNotEmpty
        ? types.first.toString()
        : '';

    return switch (first) {
      'address' => PlaceKind.address,
      'street' => PlaceKind.street,
      'poi' => PlaceKind.poi,
      'municipality' || 'municipal_district' || 'place' => PlaceKind.city,
      'region' || 'subregion' || 'county' || 'state' => PlaceKind.region,
      'country' => PlaceKind.country,
      'neighbourhood' || 'postal_code' => PlaceKind.address,
      _ => PlaceKind.other,
    };
  }

  static double? _asDouble(Object? value) => switch (value) {
    final num n => n.toDouble(),
    final String s => double.tryParse(s),
    _ => null,
  };
}
