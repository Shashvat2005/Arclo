// lib/screens/trip_history/trip_history_screen.dart

import 'package:car_tracker/models/trip.dart';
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

  Future<bool> _deleteTrip(Trip trip) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Trip'),
        content: Text('Delete "${trip.name.isNotEmpty ? trip.name : 'Unnamed trip'}"? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return false;

    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final tripId = trip.id;

    try {
      await TripService.instance.deleteTrip(tripId!);
      if (!mounted) return false;

      setState(() {
        _trips.removeWhere((t) => t.id == tripId);
      });

      scaffoldMessenger.showSnackBar(
        const SnackBar(content: Text('Trip deleted')),
      );
      return true;
    } catch (e) {
      if (!mounted) return false;
      scaffoldMessenger.showSnackBar(
        SnackBar(content: Text('Failed to delete: $e')),
      );
      return false;
    }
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

    return Scaffold(
      backgroundColor: backgroundColor,
      body: SafeArea(
        child: _buildBody(isDark, textColor),
      ),
    );
  }

  Widget _buildBody(bool isDark, Color textColor) {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    if (_trips.isEmpty) {
      return const EmptyState();
    }

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      children: [
        // App bar title area
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Trip History',
                style: TextStyle(
                  color: textColor,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Row(
                children: [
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
            ],
          ),
        ),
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
            final trip = _trips[index];
            return Dismissible(
              key: ValueKey(trip.id),
              direction: DismissDirection.endToStart,
              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 20),
                decoration: BoxDecoration(
                  color: Colors.red,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Icon(
                  Icons.delete_outline,
                  color: Colors.white,
                  size: 28,
                ),
              ),
              confirmDismiss: (direction) async {
                return await _deleteTrip(trip);
              },
              child: TripCard(
                trip: trip,
              ),
            );
          },
        ),
      ],
    );
  }
}