import 'package:latlong2/latlong.dart';

/// Display formatting for Trip Details.
///
/// Kept out of the widgets so the screen never does unit conversion inline and
/// every section renders the same value the same way.
abstract final class TripDetailFormat {
  static const String unavailable = '—';

  static const List<String> _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static const List<String> _weekdays = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  /// "Mon, Jan 5 2026"
  static String fullDate(DateTime date) =>
      '${_weekdays[date.weekday - 1]}, ${_months[date.month - 1]} ${date.day} ${date.year}';

  /// "3:07 PM"
  static String time(DateTime date, {bool showSeconds = false}) {
    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final minute = date.minute.toString().padLeft(2, '0');
    final seconds = showSeconds
        ? ':${date.second.toString().padLeft(2, '0')}'
        : '';
    return '$hour:$minute$seconds ${date.hour >= 12 ? 'PM' : 'AM'}';
  }

  /// Metres to a km string without the unit, scaling precision with magnitude.
  static String distanceValue(double metres) {
    if (!metres.isFinite) return unavailable;
    final km = metres / 1000.0;
    if (km >= 100) return km.toStringAsFixed(0);
    if (km >= 10) return km.toStringAsFixed(1);
    return km.toStringAsFixed(2);
  }

  /// "1h 32m" / "12m 05s" / "48s"
  static String duration(Duration value) {
    if (value == Duration.zero) return '0s';
    final hours = value.inHours;
    final minutes = value.inMinutes.remainder(60);
    final seconds = value.inSeconds.remainder(60);

    if (hours > 0) return '${hours}h ${minutes.toString().padLeft(2, '0')}m';
    if (minutes > 0) {
      return '${minutes}m ${seconds.toString().padLeft(2, '0')}s';
    }
    return '${seconds}s';
  }

  /// Duration read aloud by a screen reader, which should not have to
  /// pronounce "12m 05s".
  static String spokenDuration(Duration value) {
    final hours = value.inHours;
    final minutes = value.inMinutes.remainder(60);
    final seconds = value.inSeconds.remainder(60);

    final parts = <String>[
      if (hours > 0) '$hours ${hours == 1 ? 'hour' : 'hours'}',
      if (minutes > 0) '$minutes ${minutes == 1 ? 'minute' : 'minutes'}',
      if (hours == 0 && seconds > 0)
        '$seconds ${seconds == 1 ? 'second' : 'seconds'}',
    ];

    return parts.isEmpty ? '0 seconds' : parts.join(' ');
  }

  /// "25.2048, 55.2708"
  static String coordinates(LatLng position) {
    return '${position.latitude.toStringAsFixed(5)}, '
        '${position.longitude.toStringAsFixed(5)}';
  }

  /// Compact form for tight metric slots: "1:32:05" / "12:05".
  static String clock(Duration value) {
    final hours = value.inHours;
    final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }

  /// m/s to km/h, no unit.
  static String speedValue(double metresPerSecond) {
    if (!metresPerSecond.isFinite) return unavailable;
    final kmh = metresPerSecond * 3.6;
    return kmh >= 100 ? kmh.toStringAsFixed(0) : kmh.toStringAsFixed(1);
  }

  static String metres(double value, {int decimals = 0}) {
    if (!value.isFinite) return unavailable;
    return value.toStringAsFixed(decimals);
  }

  /// Signed so a net elevation loss is unambiguous.
  static String signedMetres(double value) {
    if (!value.isFinite) return unavailable;
    final rounded = value.round();
    return rounded > 0 ? '+$rounded' : '$rounded';
  }

  static String percent(double value, {int decimals = 1}) {
    if (!value.isFinite) return unavailable;
    return value.toStringAsFixed(decimals);
  }

  static String litres(double value) {
    if (!value.isFinite) return unavailable;
    return value < 10 ? value.toStringAsFixed(2) : value.toStringAsFixed(1);
  }

  static String currency(double value) {
    if (!value.isFinite) return unavailable;
    return value.toStringAsFixed(2);
  }

  static String count(int value) => '$value';
}
