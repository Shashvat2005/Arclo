import 'package:car_tracker/models/trip.dart';

/// The date a trip is filed under.
///
/// [Trip.startTime] is nullable — a recording that never got a first fix has
/// none — so grouping and sorting both fall back to [Trip.createdAt], which is
/// always set and is within seconds of the start anyway. The alternative,
/// treating a missing start as the epoch, files those trips under a January
/// 1970 heading at the bottom of the screen.
///
/// Sorting and grouping must agree on this, or a trip lands in a section it
/// does not belong to.
DateTime tripDate(Trip trip) => trip.startTime ?? trip.createdAt;

/// A month's worth of trips, in the order they should appear.
class TripMonthSection {
  const TripMonthSection({required this.label, required this.trips});

  /// Heading text, e.g. "AUGUST 2026".
  final String label;

  final List<Trip> trips;
}

const List<String> _monthNames = [
  'JANUARY',
  'FEBRUARY',
  'MARCH',
  'APRIL',
  'MAY',
  'JUNE',
  'JULY',
  'AUGUST',
  'SEPTEMBER',
  'OCTOBER',
  'NOVEMBER',
  'DECEMBER',
];

String monthLabel(DateTime date) =>
    '${_monthNames[date.month - 1]} ${date.year}';

/// Splits an already-sorted list into month sections.
///
/// Deliberately order-preserving rather than order-imposing: the caller has
/// already sorted, and re-sorting here would silently override the user's
/// choice. Sections therefore come out in the order their first trip appears,
/// which for a newest-first list means newest month first, and for
/// oldest-first means the reverse — each matching what the list itself is
/// doing. Every trip lands in exactly one section.
List<TripMonthSection> groupTripsByMonth(List<Trip> trips) {
  final sections = <TripMonthSection>[];
  final indexByLabel = <String, int>{};

  for (final trip in trips) {
    final label = monthLabel(tripDate(trip));
    final existing = indexByLabel[label];

    if (existing == null) {
      indexByLabel[label] = sections.length;
      sections.add(TripMonthSection(label: label, trips: [trip]));
    } else {
      sections[existing].trips.add(trip);
    }
  }

  return sections;
}

/// One line of the Trip History list.
///
/// Flattening sections into rows is what lets the screen use a lazy builder:
/// a nested "section of cards" layout has to build every card to know how tall
/// it is, which is exactly what a few hundred trips cannot afford.
sealed class HistoryRow {
  const HistoryRow();
}

/// The aggregate card at the top.
class SummaryRow extends HistoryRow {
  const SummaryRow();
}

class MonthRow extends HistoryRow {
  const MonthRow(this.label);

  final String label;
}

class TripRow extends HistoryRow {
  const TripRow(this.trip);

  final Trip trip;
}

/// Builds the row list for a set of already-filtered, already-sorted trips.
///
/// [grouped] is false when the user has sorted by something other than date:
/// month headings over a distance-ordered list would claim an order the list
/// does not have.
List<HistoryRow> buildHistoryRows(
  List<Trip> trips, {
  required bool grouped,
}) {
  final rows = <HistoryRow>[const SummaryRow()];

  if (!grouped) {
    rows.addAll(trips.map(TripRow.new));
    return rows;
  }

  for (final section in groupTripsByMonth(trips)) {
    rows.add(MonthRow(section.label));
    rows.addAll(section.trips.map(TripRow.new));
  }

  return rows;
}
