import 'package:car_tracker/models/offline_map.dart';
import 'package:latlong2/latlong.dart';

/// Picks which offline map to draw when more than one could.
///
/// Deterministic on purpose. Two maps covering the same city must not swap
/// places as the user pans, because a map that changes its own appearance for
/// no visible reason reads as a bug even when both maps are correct.
///
/// The rule, in order:
///
///  1. **The map the user chose.** An explicit choice outranks everything,
///     including coverage — if they picked it and it does not cover here, the
///     answer is "not covered", not "here is a different map".
///  2. **Usable.** A missing or damaged file is never a candidate.
///  3. **Covers this location.**
///  4. **Covers this zoom.** A city map at z14 beats a country map that stops
///     at z8 when the user is zoomed in.
///  5. **Smallest declared area.** The more specific map is almost always the
///     more detailed one.
///  6. **Highest maximum zoom**, as a quality proxy.
///  7. **Most recently added**, as a final tie-break so the answer is total.
abstract final class OfflineMapSelection {
  /// The map to draw at [location] and [zoom], or null when none applies.
  ///
  /// [preferredId] is the user's explicit choice. When it is set, the result
  /// is that map or nothing: silently substituting another map is how a user
  /// ends up looking at the wrong country and trusting it.
  static OfflineMap? choose({
    required List<OfflineMap> maps,
    LatLng? location,
    int? zoom,
    int? preferredId,
  }) {
    if (preferredId != null) {
      final chosen = maps.where((map) => map.id == preferredId).firstOrNull;
      if (chosen == null || !chosen.isUsable) return null;

      // Coverage is still checked, but the answer to a miss is "no map"
      // rather than "some other map".
      if (location != null && !chosen.coversLocation(location)) return null;
      return chosen;
    }

    final candidates = maps.where((map) {
      if (!map.isUsable) return false;
      if (location != null && !map.coversLocation(location)) return false;
      return true;
    }).toList();

    if (candidates.isEmpty) return null;

    candidates.sort((a, b) => _compare(a, b, zoom));
    return candidates.first;
  }

  /// Every usable map covering [location], best first.
  ///
  /// Used by the library screen to show what would be picked, and by the
  /// fallback to try the next one when the best turns out to be unreadable.
  static List<OfflineMap> rank({
    required List<OfflineMap> maps,
    LatLng? location,
    int? zoom,
  }) {
    final candidates = maps.where((map) {
      if (!map.isUsable) return false;
      if (location != null && !map.coversLocation(location)) return false;
      return true;
    }).toList();

    candidates.sort((a, b) => _compare(a, b, zoom));
    return candidates;
  }

  /// Negative when [a] should win.
  static int _compare(OfflineMap a, OfflineMap b, int? zoom) {
    if (zoom != null) {
      final aZoom = a.coversZoom(zoom);
      final bZoom = b.coversZoom(zoom);
      if (aZoom != bZoom) return aZoom ? -1 : 1;
    }

    final aSpan = a.bounds?.span;
    final bSpan = b.bounds?.span;

    // A map that declares its area is more trustworthy than one that does
    // not, and the smaller declared area is the more specific map.
    if (aSpan != null && bSpan != null && aSpan != bSpan) {
      return aSpan.compareTo(bSpan);
    }
    if (aSpan != null && bSpan == null) return -1;
    if (aSpan == null && bSpan != null) return 1;

    final aMax = a.maxZoom ?? 0;
    final bMax = b.maxZoom ?? 0;
    if (aMax != bMax) return bMax.compareTo(aMax);

    // Total order, so the choice never depends on list order.
    final byDate = b.createdAt.compareTo(a.createdAt);
    if (byDate != 0) return byDate;

    return (b.id ?? 0).compareTo(a.id ?? 0);
  }
}
