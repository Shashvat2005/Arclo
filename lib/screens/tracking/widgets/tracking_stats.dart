import 'package:flutter/material.dart';

class TrackingStats extends StatelessWidget {
  const TrackingStats({
    super.key,
    required this.rawPointsCount,
    required this.filteredPointsCount,
    this.currentPoint,
  });

  final int rawPointsCount;
  final int filteredPointsCount;
  final dynamic currentPoint;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      color: Colors.grey.shade100,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Raw Points : $rawPointsCount'),
          Text('Filtered Points : $filteredPointsCount'),
          if (currentPoint != null) ...[
            const SizedBox(height: 10),
            Text(
              'Speed : ${(currentPoint!.speed * 3.6).toStringAsFixed(1)} km/h',
            ),
            Text(
              'Accuracy : ${currentPoint!.accuracy.toStringAsFixed(1)} m',
            ),
            Text(
              'Altitude : ${currentPoint!.altitude.toStringAsFixed(1)} m',
            ),
          ],
        ],
      ),
    );
  }
}