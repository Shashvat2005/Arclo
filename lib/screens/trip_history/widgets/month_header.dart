// lib/screens/trip_history/widgets/month_header.dart

import 'package:flutter/material.dart';

class MonthHeader extends StatelessWidget {
  final String month;

  const MonthHeader({super.key, required this.month});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white70 : Colors.black54;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          month,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
        ),
        const SizedBox(height: 4),
        Divider(
          thickness: 1,
          color: isDark ? Colors.white10 : Colors.black12,
          height: 1,
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
