import 'package:latlong2/latlong.dart';

/// A geographic rectangle, in WGS84 degrees.
///
/// The one thing every offline map has to be able to answer: *does this cover
/// where I am?* Without it the app would draw a map of Dubai over a drive in
/// Salalah and show blank tiles with no explanation.
class GeoBounds {
  const GeoBounds({
    required this.west,
    required this.south,
    required this.east,
    required this.north,
  });

  /// The whole world, for archives that declare no bounds.
  static const GeoBounds world = GeoBounds(
    west: -180,
    south: -85.051129,
    east: 180,
    north: 85.051129,
  );

  final double west;
  final double south;
  final double east;
  final double north;

  /// Parses the `-180.0,-85.0,180.0,85.0` form used by MBTiles metadata.
  ///
  /// Returns null rather than a guess: an archive with a malformed bounds row
  /// should fall back to "unknown coverage", not to a rectangle nobody meant.
  static GeoBounds? tryParse(String? value) {
    if (value == null) return null;

    final parts = value.split(',');
    if (parts.length != 4) return null;

    final numbers = <double>[];
    for (final part in parts) {
      final parsed = double.tryParse(part.trim());
      if (parsed == null || !parsed.isFinite) return null;
      numbers.add(parsed);
    }

    return GeoBounds(
      west: numbers[0],
      south: numbers[1],
      east: numbers[2],
      north: numbers[3],
    ).normalized();
  }

  /// Swaps inverted edges rather than rejecting them.
  ///
  /// Plenty of real archives write their bounds the other way round, and a map
  /// that covers the right area is not worth refusing over the order of two
  /// numbers.
  GeoBounds normalized() {
    return GeoBounds(
      west: west <= east ? west : east,
      south: south <= north ? south : north,
      east: west <= east ? east : west,
      north: south <= north ? north : south,
    );
  }

  bool get isValid =>
      west.isFinite &&
      east.isFinite &&
      south.isFinite &&
      north.isFinite &&
      west >= -180 &&
      east <= 180 &&
      south >= -90 &&
      north <= 90 &&
      west <= east &&
      south <= north;

  bool contains(LatLng point) {
    return point.latitude >= south &&
        point.latitude <= north &&
        point.longitude >= west &&
        point.longitude <= east;
  }

  /// Rough area in square degrees, used only to compare two candidate maps.
  ///
  /// Not a real area — degrees of longitude shrink toward the poles — but it
  /// is monotonic in extent, which is all the tie-breaker needs.
  double get span => (east - west).abs() * (north - south).abs();

  LatLng get center => LatLng((south + north) / 2, (west + east) / 2);

  String get storageValue => '$west,$south,$east,$north';

  /// A short phrase for a list row.
  ///
  /// Deliberately geographic rather than a place name. Turning a rectangle
  /// into "Oman" needs a reverse geocoder, which means sending the user's
  /// imported map's coverage to a server — exactly what an offline map is
  /// for avoiding. A latitude and longitude is less friendly and entirely
  /// true.
  String get summary {
    if (span >= GeoBounds.world.span * 0.9) return 'Worldwide';

    final middle = center;
    final lat = middle.latitude;
    final lon = middle.longitude;

    return 'Around ${lat.abs().toStringAsFixed(1)}°${lat >= 0 ? 'N' : 'S'}, '
        '${lon.abs().toStringAsFixed(1)}°${lon >= 0 ? 'E' : 'W'}';
  }

  /// "12.98, 77.59 to 13.05, 77.65", for the details sheet.
  String describe() {
    String coordinate(double lat, double lon) =>
        '${lat.toStringAsFixed(2)}, ${lon.toStringAsFixed(2)}';

    return '${coordinate(south, west)} to ${coordinate(north, east)}';
  }

  @override
  bool operator ==(Object other) =>
      other is GeoBounds &&
      other.west == west &&
      other.south == south &&
      other.east == east &&
      other.north == north;

  @override
  int get hashCode => Object.hash(west, south, east, north);

  @override
  String toString() => 'GeoBounds($storageValue)';
}
