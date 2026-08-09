import 'package:flutter/material.dart';
import 'package:car_tracker/screens/tracking/widgets/action_button.dart';
import 'package:car_tracker/screens/tracking/widgets/live_stats_panel.dart';
import 'package:car_tracker/screens/tracking/widgets/tracking_float_button.dart';
import 'package:car_tracker/screens/tracking/widgets/tracking_map_placeholder.dart';
import 'package:car_tracker/screens/tracking/widgets/tracking_top_bar.dart';

class LiveTrackingScreen extends StatefulWidget {
  const LiveTrackingScreen({super.key});

  @override
  State<LiveTrackingScreen> createState() => _LiveTrackingScreenState();
}

class _LiveTrackingScreenState extends State<LiveTrackingScreen> {
  bool isPaused = false;
  bool isFollowMode = true;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: Column(
        children: [
          TrackingTopBar(elapsedTime: '00:37:12'),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Stack(
                  children: [
                    const TrackingMapPlaceholder(),
                    Positioned(
                      top: 12,
                      right: 12,
                      child: Column(
                        children: [
                          TrackingFloatButton(
                            icon: Icons.explore_outlined,
                            isDark: isDark,
                            onTap: () {},
                          ),
                          const SizedBox(height: 6),
                          TrackingFloatButton(
                            icon: Icons.my_location,
                            isDark: isDark,
                            onTap: () {},
                          ),
                          const SizedBox(height: 6),
                          TrackingFloatButton(
                            icon: Icons.navigation,
                            isDark: isDark,
                            isActive: isFollowMode,
                            onTap: () {
                              setState(() {
                                isFollowMode = !isFollowMode;
                              });
                            },
                          ),
                          const SizedBox(height: 6),
                          TrackingFloatButton(
                            icon: Icons.layers_outlined,
                            isDark: isDark,
                            onTap: () {},
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: LiveStatsPanel(isDark: isDark),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Row(
              children: [
                Expanded(
                  child: ActionButton(
                    label: isPaused ? 'Resume' : 'Pause',
                    icon: isPaused ? Icons.play_arrow : Icons.pause,
                    color: const Color(0xFF2563EB),
                    onTap: () {
                      setState(() {
                        isPaused = !isPaused;
                      });
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ActionButton(
                    label: 'Finish',
                    icon: Icons.stop,
                    color: Colors.red,
                    onTap: () {},
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }
}
