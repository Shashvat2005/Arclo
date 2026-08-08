import 'package:flutter/material.dart';

class TrackingLogs extends StatelessWidget {
  const TrackingLogs({
    super.key,
    required this.logs,
  });

  final List<String> logs;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 120,
      width: double.infinity,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.black,
        border: Border.all(color: Colors.grey),
      ),
      child: ListView.builder(
        reverse: true,
        itemCount: logs.length,
        itemBuilder: (context, index) {
          return Text(
            logs[index],
            style: const TextStyle(
              color: Colors.green,
              fontSize: 12,
              fontFamily: 'monospace',
            ),
          );
        },
      ),
    );
  }
}