import 'package:flutter/material.dart';

class TrackingButtons extends StatelessWidget {
  const TrackingButtons({
    super.key,
    required this.isTracking,
    required this.onStart,
    required this.onStop,
  });

  final bool isTracking;
  final VoidCallback onStart;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: ElevatedButton(
              onPressed: isTracking ? null : onStart,
              child: const Text('START'),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: ElevatedButton(
              onPressed: isTracking ? onStop : null,
              child: const Text('STOP'),
            ),
          ),
        ],
      ),
    );
  }
}
