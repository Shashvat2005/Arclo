import 'package:latlong2/latlong.dart';

/// Reads a coordinate the user typed, without asking anyone.
///
/// Runs before any geocoding request: somebody who pastes a pair of numbers
/// knows exactly where they want to go, and sending that to a search service
/// costs a round trip to be told what the string already said.
///
/// **On `lon, lat` order.** Auto-detecting a swapped pair is deliberately not
/// done. The rule would have to be "if the first number is outside ±90, treat
/// it as longitude", and that silently reinterprets `100, 20` — a typo for a
/// latitude of 10.0, or a Jakarta longitude — as a point in the South China
/// Sea with no way for the user to tell. Longitude-first input is supported,
/// but only when it says so: `106.8272 E, -6.1754 S` is unambiguous and is
/// accepted in either order.
abstract final class CoordinateParser {
  /// Latitude and longitude separated by a comma, or by whitespace.
  ///
  /// Optional hemisphere letters on either or both values, before or after
  /// the number, which is how coordinates are written on signs and in most
  /// places people copy them from.
  static final RegExp _pair = RegExp(
    r'^\s*'
    r'([NSEW]?)\s*(-?\d+(?:\.\d+)?)\s*°?\s*([NSEW]?)'
    r'\s*(?:,|\s)\s*'
    r'([NSEW]?)\s*(-?\d+(?:\.\d+)?)\s*°?\s*([NSEW]?)'
    r'\s*$',
    caseSensitive: false,
  );

  /// The coordinate [input] describes, or null when it is not one.
  ///
  /// Null rather than an exception: "this is not a coordinate" is the
  /// overwhelmingly common answer — most searches are place names — and it is
  /// not an error.
  static LatLng? parse(String input) {
    final match = _pair.firstMatch(input);
    if (match == null) return null;

    final first = _Value.from(
      prefix: match.group(1),
      number: match.group(2)!,
      suffix: match.group(3),
    );
    final second = _Value.from(
      prefix: match.group(4),
      number: match.group(5)!,
      suffix: match.group(6),
    );

    if (first == null || second == null) return null;

    // A value can only carry one hemisphere letter, and two letters for the
    // same axis is not a coordinate.
    if (first.axis != null && first.axis == second.axis) return null;

    final latitudeFirst = switch ((first.axis, second.axis)) {
      (_Axis.latitude, _) => true,
      (_, _Axis.latitude) => false,
      (_Axis.longitude, _) => false,
      (_, _Axis.longitude) => true,
      // Neither said. The written convention is latitude first, and guessing
      // otherwise from the magnitudes is the silent reinterpretation this
      // parser exists to avoid.
      _ => true,
    };

    final latitude = latitudeFirst ? first.signed : second.signed;
    final longitude = latitudeFirst ? second.signed : first.signed;

    if (!latitude.isFinite || !longitude.isFinite) return null;
    if (latitude < -90 || latitude > 90) return null;
    if (longitude < -180 || longitude > 180) return null;

    return LatLng(latitude, longitude);
  }

  /// Whether [input] is a coordinate, for deciding whether to search at all.
  static bool looksLikeCoordinates(String input) => parse(input) != null;

  /// `28.6139° N, 77.2090° E` — how the app writes a coordinate everywhere.
  ///
  /// Signed degrees are what the code passes around; hemispheres are what
  /// people read. Four decimal places is about eleven metres, which is finer
  /// than a destination pin needs to be.
  static String format(LatLng point, {int decimals = 4}) {
    String part(double value, String positive, String negative) =>
        '${value.abs().toStringAsFixed(decimals)}° '
        '${value >= 0 ? positive : negative}';

    return '${part(point.latitude, 'N', 'S')}, '
        '${part(point.longitude, 'E', 'W')}';
  }
}

enum _Axis { latitude, longitude }

/// One number and whatever hemisphere it was labelled with.
class _Value {
  const _Value(this.magnitude, this.axis, this.negative);

  final double magnitude;
  final _Axis? axis;
  final bool negative;

  double get signed => negative ? -magnitude : magnitude;

  static _Value? from({
    required String? prefix,
    required String number,
    required String? suffix,
  }) {
    final letters = [
      if (prefix != null && prefix.isNotEmpty) prefix.toUpperCase(),
      if (suffix != null && suffix.isNotEmpty) suffix.toUpperCase(),
    ];

    // `N 28.6 S` is not a coordinate, it is a typo.
    if (letters.length > 1) return null;

    final value = double.tryParse(number);
    if (value == null) return null;

    if (letters.isEmpty) return _Value(value.abs(), null, value < 0);

    final letter = letters.single;
    final axis = (letter == 'N' || letter == 'S')
        ? _Axis.latitude
        : _Axis.longitude;

    // A minus sign and a southern hemisphere letter say the same thing twice;
    // saying it twice with different signs is a contradiction.
    if (value < 0) return null;

    return _Value(value, axis, letter == 'S' || letter == 'W');
  }
}
