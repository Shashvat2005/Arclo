// lib/screens/trip_history/trip_history_screen.dart

import 'package:car_tracker/enums/navigation_page.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/screens/Navigation/Navigation.dart';
import 'package:car_tracker/screens/trip_history/widgets/trip_card.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:flutter/material.dart';
import 'widgets/trip_summary_card.dart';
import 'widgets/empty_state.dart';

class TripHistoryScreen extends StatefulWidget {
  const TripHistoryScreen({super.key});

  @override
  State<TripHistoryScreen> createState() => _TripHistoryScreenState();
}

class _TripHistoryScreenState extends State<TripHistoryScreen> {
  List<Trip> _trips = [];

  bool _loading = true;

  Future<void> _loadTrips() async {
    final trips = await TripService.instance.getTrips();

    if (!mounted) return;

    setState(() {
      _trips = trips;
      _loading = false;
    });
  }

  @override
  void initState() {
    super.initState();

    _loadTrips();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = isDark
        ? const Color(0xFF121212)
        : const Color(0xFFF8FAFC);
    final textColor = isDark ? Colors.white : Colors.black;

    if (_loading) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }
    if (_trips.isEmpty) {
      return Scaffold(
        backgroundColor: backgroundColor,
        body: const SafeArea(child: EmptyState()),
      );
    }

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
                  trips: _trips,
                ),
                const SizedBox(height: 24),

                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _trips.length,
                  separatorBuilder: (_, __) =>
                      const SizedBox(height: 14),
                  itemBuilder: (context, index) {
                    return TripCard(
                      trip: _trips[index],
                    );
                  },
                ),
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
        ],
      ),
    );
  }
}
