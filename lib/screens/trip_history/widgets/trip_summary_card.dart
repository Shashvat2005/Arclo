// lib/screens/trip_history/widgets/trip_summary_card.dart

import 'package:flutter/material.dart';

class TripSummaryCard extends StatelessWidget {
  final int trips;
  final String distance;
  final String drivingTime;
  final String average;

  const TripSummaryCard({
    super.key,
    required this.trips,
    required this.distance,
    required this.drivingTime,
    required this.average,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? const Color(0xFF1E1E1E) : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subtitleColor = isDark ? Colors.white70 : Colors.black54;
    const iconColor = Color(0xFF2563EB);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 20,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          _SummaryItem(
            icon: Icons.map,
            value: trips.toString(),
            label: 'Trips',
            iconColor: iconColor,
            textColor: textColor,
            subtitleColor: subtitleColor,
          ),
          _SummaryItem(
            icon: Icons.explore,
            value: distance,
            label: 'Distance',
            iconColor: iconColor,
            textColor: textColor,
            subtitleColor: subtitleColor,
          ),
          _SummaryItem(
            icon: Icons.timer,
            value: drivingTime,
            label: 'Driving Time',
            iconColor: iconColor,
            textColor: textColor,
            subtitleColor: subtitleColor,
          ),
          _SummaryItem(
            icon: Icons.insights,
            value: average,
            label: 'Average',
            iconColor: iconColor,
            textColor: textColor,
            subtitleColor: subtitleColor,
          ),
        ],
      ),
    );
  }
}

class _SummaryItem extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final Color iconColor;
  final Color textColor;
  final Color subtitleColor;

  const _SummaryItem({
    required this.icon,
    required this.value,
    required this.label,
    required this.iconColor,
    required this.textColor,
    required this.subtitleColor,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Icon(icon, color: iconColor, size: 24),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: subtitleColor,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}