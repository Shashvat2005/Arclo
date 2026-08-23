import 'package:latlong2/latlong.dart';

/// What kind of thing a search result is.
enum PlaceKind {
  address,
  street,
  poi,
  business,
  landmark,
  city,
  region,
  country,
  coordinate,
  other;

  String get label => switch (this) {
    PlaceKind.address => 'Address',
    PlaceKind.street => 'Road',
    PlaceKind.poi => 'Place',
    PlaceKind.business => 'Business',
    PlaceKind.landmark => 'Landmark',
    PlaceKind.city => 'City',
    PlaceKind.region => 'Region',
    PlaceKind.country => 'Country',
    PlaceKind.coordinate => 'Coordinates',
    PlaceKind.other => 'Place',
  };
}

/// One thing the user could navigate to.
class GeoPlace {
  const GeoPlace({
    required this.title,
    required this.coordinate,
    this.subtitle = '',
    this.kind = PlaceKind.other,
  });

  /// What it is called: "India Gate".
  final String title;

  /// Where it is, in words: "Kartavya Path, New Delhi".
  final String subtitle;

  final LatLng coordinate;
  final PlaceKind kind;

  @override
  bool operator ==(Object other) =>
      other is GeoPlace &&
      other.title == title &&
      other.coordinate == coordinate;

  @override
  int get hashCode => Object.hash(title, coordinate);

  /// Never prints the coordinate's provenance or any request detail.
  @override
  String toString() => 'GeoPlace($title, ${kind.name})';
}

/// Why a search could not be answered.
enum GeocodingProblem {
  notConfigured,
  offline,
  timedOut,
  serverUnavailable,
  rateLimited,
  malformedResponse,
  noResults;

  String get message => switch (this) {
    GeocodingProblem.notConfigured =>
      'Search needs a MapTiler API key. Add one in Settings › Maps.',
    GeocodingProblem.offline =>
      'Search needs a connection. You can still choose a destination on the '
          'map.',
    GeocodingProblem.timedOut => 'The search took too long to answer.',
    GeocodingProblem.serverUnavailable =>
      'The search service could not be reached.',
    GeocodingProblem.rateLimited =>
      'The search service is rate limiting this app. Try again shortly.',
    GeocodingProblem.malformedResponse =>
      'The search service sent an answer this app could not read.',
    GeocodingProblem.noResults => 'Nothing found for that search.',
  };

  bool get isRetryable => switch (this) {
    GeocodingProblem.timedOut ||
    GeocodingProblem.serverUnavailable ||
    GeocodingProblem.rateLimited ||
    GeocodingProblem.offline => true,
    _ => false,
  };
}

class GeocodingFailure implements Exception {
  const GeocodingFailure(this.problem, [this.detail]);

  final GeocodingProblem problem;

  /// Never the query string with a key appended, and never a URL.
  final String? detail;

  String get message => problem.message;

  @override
  String toString() => 'GeocodingFailure(${problem.name})';
}

/// Turns what the user typed into places they could go.
///
/// Separate from [RoutingProvider] because they are separate services with
/// separate keys and separate failure modes: search can be down while routing
/// works, and a user with an offline map has neither.
abstract class GeocodingProvider {
  String get name;

  bool get isConfigured;

  /// Searches for [query].
  ///
  /// [near] biases results towards the vehicle, which is the difference
  /// between "Station Road" meaning the one two streets away and the one in
  /// another country. Optional: the app must work before the first fix.
  ///
  /// Throws [GeocodingFailure].
  Future<List<GeoPlace>> search(String query, {LatLng? near});

  /// Names a coordinate, where the backend can.
  ///
  /// Returns null rather than throwing when there is simply no name: a
  /// destination dropped on a field is still a perfectly good destination,
  /// and this is decoration.
  Future<GeoPlace?> describe(LatLng point) async => null;

  void cancel();

  void dispose() {}
}
