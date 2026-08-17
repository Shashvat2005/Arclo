import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/screens/trip_history/trip_grouping.dart';
import 'package:flutter_test/flutter_test.dart';

Trip trip({
  required String name,
  DateTime? start,
  DateTime? created,
  double distance = 10000,
}) {
  return Trip(
    name: name,
    vehicleId: 1,
    createdAt: created ?? start ?? DateTime(2026, 1, 1),
    startTime: start,
    startLatitude: 0,
    startLongitude: 0,
    totalDistance: distance,
    totalDuration: 600,
  );
}

/// Newest first, the way the screen sorts before grouping.
List<Trip> newestFirst(List<Trip> trips) {
  final sorted = List<Trip>.from(trips)
    ..sort((a, b) => tripDate(b).compareTo(tripDate(a)));
  return sorted;
}

void main() {
  group('the date a trip is filed under', () {
    test('is its start time when it has one', () {
      final t = trip(
        name: 'Drive',
        start: DateTime(2026, 8, 3, 9),
        created: DateTime(2026, 8, 3, 8, 59),
      );

      expect(tripDate(t), DateTime(2026, 8, 3, 9));
    });

    test('falls back to creation rather than to 1970', () {
      // A recording that never got a first fix has no start time. Treating
      // that as the epoch files it under a January 1970 heading.
      final t = trip(name: 'No fix', created: DateTime(2026, 8, 3, 9));

      expect(tripDate(t), DateTime(2026, 8, 3, 9));
      expect(monthLabel(tripDate(t)), 'AUGUST 2026');
    });
  });

  group('month labels', () {
    test('read as month and year in caps', () {
      expect(monthLabel(DateTime(2026, 8, 16)), 'AUGUST 2026');
      expect(monthLabel(DateTime(2026, 1, 1)), 'JANUARY 2026');
      expect(monthLabel(DateTime(2025, 12, 31)), 'DECEMBER 2025');
    });
  });

  group('grouping', () {
    test('splits a newest-first list into newest-month-first sections', () {
      final sections = groupTripsByMonth(
        newestFirst([
          trip(name: 'Aug early', start: DateTime(2026, 8, 2)),
          trip(name: 'Jul', start: DateTime(2026, 7, 20)),
          trip(name: 'Aug late', start: DateTime(2026, 8, 16)),
        ]),
      );

      expect(sections.map((s) => s.label), ['AUGUST 2026', 'JULY 2026']);
      expect(sections.first.trips.map((t) => t.name), [
        'Aug late',
        'Aug early',
      ]);
      expect(sections.last.trips.map((t) => t.name), ['Jul']);
    });

    test('keeps the same month in different years apart', () {
      final sections = groupTripsByMonth(
        newestFirst([
          trip(name: 'This August', start: DateTime(2026, 8, 5)),
          trip(name: 'Last August', start: DateTime(2025, 8, 5)),
        ]),
      );

      expect(sections.map((s) => s.label), ['AUGUST 2026', 'AUGUST 2025']);
      expect(sections.every((s) => s.trips.length == 1), isTrue);
    });

    test('crosses a year boundary in order', () {
      final sections = groupTripsByMonth(
        newestFirst([
          trip(name: 'Jan', start: DateTime(2026, 1, 4)),
          trip(name: 'Dec', start: DateTime(2025, 12, 30)),
          trip(name: 'Feb', start: DateTime(2026, 2, 1)),
        ]),
      );

      expect(sections.map((s) => s.label), [
        'FEBRUARY 2026',
        'JANUARY 2026',
        'DECEMBER 2025',
      ]);
    });

    test('no trip appears twice, and none goes missing', () {
      final trips = newestFirst([
        for (var day = 1; day <= 20; day++)
          trip(name: 'Aug $day', start: DateTime(2026, 8, day)),
        for (var day = 1; day <= 10; day++)
          trip(name: 'Jul $day', start: DateTime(2026, 7, day)),
      ]);

      final sections = groupTripsByMonth(trips);
      final grouped = sections.expand((s) => s.trips).toList();

      expect(grouped.length, trips.length);
      expect(grouped.map((t) => t.name).toSet().length, trips.length);
      expect(grouped.map((t) => t.name), trips.map((t) => t.name));
    });

    test('an oldest-first list gets oldest-month-first sections', () {
      // Grouping follows the sort rather than overriding it.
      final oldestFirst =
          newestFirst([
            trip(name: 'Aug', start: DateTime(2026, 8, 2)),
            trip(name: 'Jul', start: DateTime(2026, 7, 20)),
          ]).reversed.toList();

      final sections = groupTripsByMonth(oldestFirst);

      expect(sections.map((s) => s.label), ['JULY 2026', 'AUGUST 2026']);
    });

    test('an empty list produces no sections', () {
      expect(groupTripsByMonth(const []), isEmpty);
    });
  });

  group('rows for the lazy list', () {
    test('start with the summary, then a heading before each month', () {
      final rows = buildHistoryRows(
        newestFirst([
          trip(name: 'Aug', start: DateTime(2026, 8, 2)),
          trip(name: 'Jul', start: DateTime(2026, 7, 20)),
        ]),
        grouped: true,
      );

      expect(rows[0], isA<SummaryRow>());
      expect((rows[1] as MonthRow).label, 'AUGUST 2026');
      expect((rows[2] as TripRow).trip.name, 'Aug');
      expect((rows[3] as MonthRow).label, 'JULY 2026');
      expect((rows[4] as TripRow).trip.name, 'Jul');
      expect(rows.length, 5);
    });

    test('a non-chronological sort gets no headings at all', () {
      final rows = buildHistoryRows(
        [
          trip(name: 'Long', start: DateTime(2026, 8, 2), distance: 90000),
          trip(name: 'Short', start: DateTime(2026, 7, 20), distance: 1000),
        ],
        grouped: false,
      );

      expect(rows.whereType<MonthRow>(), isEmpty);
      expect(rows.whereType<TripRow>().map((r) => r.trip.name), [
        'Long',
        'Short',
      ]);
    });

    test('every trip is represented exactly once either way', () {
      final trips = newestFirst([
        for (var day = 1; day <= 15; day++)
          trip(name: 'T$day', start: DateTime(2026, 8, day)),
        for (var day = 1; day <= 15; day++)
          trip(name: 'J$day', start: DateTime(2026, 7, day)),
      ]);

      for (final grouped in [true, false]) {
        final rows = buildHistoryRows(trips, grouped: grouped);
        final names = rows.whereType<TripRow>().map((r) => r.trip.name);

        expect(names.length, 30, reason: 'grouped: $grouped');
        expect(names.toSet().length, 30, reason: 'grouped: $grouped');
      }
    });

    test('an empty result set is just the summary', () {
      final rows = buildHistoryRows(const [], grouped: true);

      expect(rows, hasLength(1));
      expect(rows.single, isA<SummaryRow>());
    });
  });
}
