/// How navigation writes distances and times.
///
/// Its own file because a guidance card, a preview sheet and a details screen
/// all have to agree: "250 m" on the card and "0.25 km" in the preview for
/// the same number reads as two different facts.
abstract final class NavigationFormat {
  /// "250 m", "1.2 km", "18 km".
  ///
  /// Metres below a kilometre, rounded to something a driver can act on —
  /// nobody turns in 247 metres.
  static String distance(double metres) {
    if (!metres.isFinite || metres < 0) return '—';

    if (metres < 1000) {
      if (metres < 10) return '${metres.round()} m';
      final rounded = (metres / 10).round() * 10;
      return '$rounded m';
    }

    final km = metres / 1000;
    if (km < 10) return '${km.toStringAsFixed(1)} km';
    return '${km.round()} km';
  }

  /// "18 min", "1 h 24 min", "45 s".
  static String duration(double seconds) {
    if (!seconds.isFinite || seconds < 0) return '—';

    final total = seconds.round();
    if (total < 60) return '$total s';

    final minutes = total ~/ 60;
    if (minutes < 60) return '$minutes min';

    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return rest == 0 ? '$hours h' : '$hours h $rest min';
  }

  /// "7:42 PM" — the clock time of arrival.
  static String clock(DateTime time) {
    final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute ${time.hour < 12 ? 'AM' : 'PM'}';
  }

  /// "60" — a speed in km/h, from metres per second.
  static String speedKmh(double metresPerSecond) {
    if (!metresPerSecond.isFinite || metresPerSecond < 0) return '—';
    return (metresPerSecond * 3.6).round().toString();
  }
}
