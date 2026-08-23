import 'package:latlong2/latlong.dart';

/// Decodes Google's encoded-polyline format.
///
/// Valhalla returns route geometry this way, at six decimal places rather
/// than the original five — a difference of about ten centimetres per point,
/// and a factor of ten in every coordinate if the precision is assumed wrong.
/// A route decoded at the wrong precision lands in the sea off Africa, which
/// is at least an obvious failure.
abstract final class PolylineCodec {
  /// Valhalla's precision: 1e6.
  static const int valhallaPrecision = 6;

  /// The original Google precision: 1e5.
  static const int googlePrecision = 5;

  static List<LatLng> decode(String encoded, {int precision = 6}) {
    if (encoded.isEmpty) return const [];

    final factor = _pow10(precision);
    final points = <LatLng>[];

    var index = 0;
    var latitude = 0;
    var longitude = 0;

    while (index < encoded.length) {
      final latitudeDelta = _readValue(encoded, index);
      if (latitudeDelta == null) return points;
      index = latitudeDelta.next;
      latitude += latitudeDelta.value;

      final longitudeDelta = _readValue(encoded, index);
      if (longitudeDelta == null) return points;
      index = longitudeDelta.next;
      longitude += longitudeDelta.value;

      points.add(LatLng(latitude / factor, longitude / factor));
    }

    return points;
  }

  /// One varint-style value and where it ended, or null if the string ran out
  /// mid-value — a truncated response, rather than a reason to throw.
  static ({int value, int next})? _readValue(String encoded, int start) {
    var index = start;
    var shift = 0;
    var result = 0;
    int byte;

    do {
      if (index >= encoded.length) return null;
      byte = encoded.codeUnitAt(index++) - 63;
      result |= (byte & 0x1F) << shift;
      shift += 5;
    } while (byte >= 0x20);

    // The low bit is the sign, the rest is the magnitude.
    final value = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
    return (value: value, next: index);
  }

  static double _pow10(int exponent) {
    var value = 1.0;
    for (var i = 0; i < exponent; i++) {
      value *= 10;
    }
    return value;
  }
}
