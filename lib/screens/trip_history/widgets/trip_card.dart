// lib/screens/trip_history/widgets/trip_card.dart

import 'package:flutter/material.dart';
import '../trip_model.dart';

class TripCard extends StatelessWidget {
  final Trip trip;
  const TripCard({super.key, required this.trip});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? const Color(0xFF1E1E1E) : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subtitleColor = isDark ? Colors.white70 : Colors.black54;
    const primaryBlue = Color(0xFF2563EB);

    return Material(
      color: cardColor,
      borderRadius: BorderRadius.circular(20),
      elevation: 2,
      shadowColor: Colors.black.withOpacity(0.05),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () {
          // Navigation placeholder
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Route thumbnail placeholder
              Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: LinearGradient(
                    colors: [primaryBlue, primaryBlue.withOpacity(0.7)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: const Center(
                  child: Icon(Icons.route, color: Colors.white, size: 32),
                ),
              ),
              const SizedBox(width: 16),
              // Trip details
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trip.title,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${trip.date} · ${trip.time}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: subtitleColor,
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Stats row 1
                    Row(
                      children: [
                        _buildStat(Icons.route, '${trip.distance.round()} km', 'Distance',
                            subtitleColor, textColor),
                        const SizedBox(width: 16),
                        _buildStat(Icons.schedule, trip.drivingTime, 'Driving Time',
                            subtitleColor, textColor),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // Stats row 2
                    Row(
                      children: [
                        _buildStat(Icons.speed, '${trip.avgSpeed.round()} km/h', 'Average',
                            subtitleColor, textColor),
                        const SizedBox(width: 16),
                        _buildStat(Icons.rocket_launch, '${trip.maxSpeed.round()} km/h',
                            'Maximum', subtitleColor, textColor),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right, color: subtitleColor),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStat(
      IconData icon, String value, String label, Color subtitleColor, Color textColor) {
    return Expanded(
      child: Row(
        children: [
          Icon(icon, size: 18, color: subtitleColor),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: textColor,
                  ),
                ),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: subtitleColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}