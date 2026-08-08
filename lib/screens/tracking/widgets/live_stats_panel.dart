import 'package:flutter/material.dart';
import 'live_stat_item.dart';

class LiveStatsPanel extends StatelessWidget {
  const LiveStatsPanel({
    super.key,
    required this.isDark,
  });

  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: isDark
              ? const Color(0xFF1C1C1E).withValues(alpha: 0.88)
              : Colors.white.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.white.withValues(alpha: 0.5),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.07),
              blurRadius: 20,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 1.6,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          children: [
            LiveStatItem(
              value: '98',
              unit: 'km/h',
              label: 'Current',
              isHighlight: true,
              isDark: isDark,
            ),
            LiveStatItem(
              value: '91',
              unit: 'km/h',
              label: 'Avg',
              isDark: isDark,
            ),
            LiveStatItem(
              value: '127',
              unit: 'km/h',
              label: 'Max',
              isDark: isDark,
            ),
            LiveStatItem(
              value: '142.6',
              unit: 'km',
              label: 'Distance',
              isDark: isDark,
            ),
            LiveStatItem(
              value: '1h 32m',
              label: 'Moving Time',
              isDark: isDark,
            ),
            LiveStatItem(value: '6m', label: 'Stopped', isDark: isDark),
            LiveStatItem(
              value: '18',
              unit: 'm',
              label: 'Elevation',
              isDark: isDark,
            ),
            LiveStatItem(value: '3 m', label: 'GPS Acc', isDark: isDark),
          ],
        ),
      ),
    );
  }
}