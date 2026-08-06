// lib/screens/trip_history/trip_history_screen.dart

import 'package:car_tracker/enums/navigation_page.dart';
import 'package:car_tracker/screens/Navigation/Navigation.dart';
import 'package:flutter/material.dart';
import 'trip_model.dart';
import 'widgets/trip_summary_card.dart';
import 'widgets/trip_card.dart';
import 'widgets/month_header.dart';
import 'widgets/empty_state.dart';

class TripHistoryScreen extends StatelessWidget {
  const TripHistoryScreen({super.key});

  final List<Trip> _trips = const [
    Trip(
      title: 'Dubai Evening Drive',
      date: '5 Aug 2026',
      time: '6:14 PM',
      distance: 199,
      drivingTime: '2h 18m',
      avgSpeed: 91,
      maxSpeed: 127,
    ),
    Trip(
      title: 'Office Commute',
      date: '4 Aug 2026',
      time: '8:02 AM',
      distance: 32,
      drivingTime: '0h 48m',
      avgSpeed: 40,
      maxSpeed: 82,
    ),
    Trip(
      title: 'Night Drive',
      date: '3 Aug 2026',
      time: '10:30 PM',
      distance: 74,
      drivingTime: '1h 02m',
      avgSpeed: 71,
      maxSpeed: 105,
    ),
    Trip(
      title: 'Sharjah Run',
      date: '1 Aug 2026',
      time: '7:15 AM',
      distance: 48,
      drivingTime: '0h 55m',
      avgSpeed: 52,
      maxSpeed: 88,
    ),
    Trip(
      title: 'Mountain Drive',
      date: '28 Jul 2026',
      time: '5:00 AM',
      distance: 312,
      drivingTime: '4h 12m',
      avgSpeed: 74,
      maxSpeed: 135,
    ),
    Trip(
      title: 'Coastal Cruise',
      date: '25 Jul 2026',
      time: '4:45 PM',
      distance: 87,
      drivingTime: '1h 25m',
      avgSpeed: 61,
      maxSpeed: 98,
    ),
    Trip(
      title: 'Late Night Loop',
      date: '20 Jul 2026',
      time: '11:55 PM',
      distance: 53,
      drivingTime: '0h 58m',
      avgSpeed: 55,
      maxSpeed: 90,
    ),
    Trip(
      title: 'Weekend Getaway',
      date: '15 Jul 2026',
      time: '9:30 AM',
      distance: 245,
      drivingTime: '2h 55m',
      avgSpeed: 84,
      maxSpeed: 121,
    ),
  ];

  Map<String, List<Trip>> _groupByMonth() {
    final map = <String, List<Trip>>{};
    for (final trip in _trips) {
      final parts = trip.date.split(' ');
      final monthYear = '${parts[1]} ${parts[2]}'; // e.g., "Aug 2026"
      map.putIfAbsent(monthYear, () => []).add(trip);
    }
    return map;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = isDark
        ? const Color(0xFF121212)
        : const Color(0xFFF8FAFC);
    final textColor = isDark ? Colors.white : Colors.black;
    final grouped = _groupByMonth();

    if (_trips.isEmpty) {
      return Scaffold(
        backgroundColor: backgroundColor,
        body: const SafeArea(child: EmptyState()),
      );
    }

    final totalTrips = _trips.length;
    final totalDistance = _trips.fold(0.0, (sum, t) => sum + t.distance);

    int totalMinutes = 0;
    for (final t in _trips) {
      final parts = t.drivingTime.split(' ');
      int h = 0, m = 0;
      for (final p in parts) {
        if (p.endsWith('h')) {
          h = int.tryParse(p.replaceAll('h', '')) ?? 0;
        } else if (p.endsWith('m')) {
          m = int.tryParse(p.replaceAll('m', '')) ?? 0;
        }
      }
      totalMinutes += h * 60 + m;
    }
    final totalHours = totalMinutes ~/ 60;
    final totalRemainMinutes = totalMinutes % 60;
    final totalDrivingTimeStr = '${totalHours}h ${totalRemainMinutes}m';
    final avgDistancePerTrip = totalTrips > 0
        ? (totalDistance / totalTrips).round()
        : 0;

    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: backgroundColor,
        elevation: 0,
        centerTitle: true,
        title: Text(
          'Trip History',
          style: TextStyle(
            color: textColor,
            fontSize: 24,
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.search, color: textColor),
            onPressed: () {},
          ),
          IconButton(
            icon: Icon(Icons.filter_list, color: textColor),
            onPressed: () {},
          ),
        ],
      ),
      body: Stack(
        children: [
          SafeArea(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              children: [
                // Summary Card
                TripSummaryCard(
                  trips: totalTrips,
                  distance: '${totalDistance.round()} km',
                  drivingTime: totalDrivingTimeStr,
                  average: '$avgDistancePerTrip km/day',
                ),
                const SizedBox(height: 24),
                // Grouped trip sections
                ...grouped.entries.expand((entry) {
                  final month = entry.key;
                  final trips = entry.value;
                  return [
                    MonthHeader(month: month),
                    const SizedBox(height: 12),
                    ...trips.map(
                      (trip) => Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: TripCard(trip: trip),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ];
                }),
                const SizedBox(height: 24),
              ],
            ),
          ),
          Positioned(
            bottom: 0,
            left: 12,
            right: 12,
            child: Navigation(
              isDark: isDark,
              currentPage: NavigationPage.trips,
            ),
          ),
        ]
      ),
    );
  }
}
