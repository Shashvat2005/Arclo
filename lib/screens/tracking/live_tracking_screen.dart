import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/screens/tracking/widgets/live_stats_panel.dart';
import 'package:car_tracker/screens/tracking/widgets/tracking_map_placeholder.dart';
import 'package:car_tracker/screens/tracking/widgets/tracking_top_bar.dart';
import 'package:flutter/material.dart';

/// A design study for a dedicated tracking screen. Retained on purpose, and
/// every one of these is true of it today:
///
///  * **not production tracking** — live tracking runs on [HomeScreen];
///  * **not reachable** — nothing in the app routes here, by design;
///  * **not connected to GPS** — it holds no LocationService, no subscription
///    and no TripService call; every readout below is a hard-coded string and
///    the map is an illustration;
///  * **not a second tracking implementation** — there is no recording logic
///    here to diverge from the real one.
///
/// Kept because it is the intended look of a future pushed tracking screen.
/// Connecting it is not a UI job: the recording lifecycle would first have to
/// move out of HomeScreen into a session object owned above the navigation
/// shell, so that pushing and popping a route cannot start or stop a trip.
/// Until that happens, do not route to this screen.
class LiveTrackingScreen extends StatefulWidget {
  const LiveTrackingScreen({super.key});

  @override
  State<LiveTrackingScreen> createState() => _LiveTrackingScreenState();
}

class _LiveTrackingScreenState extends State<LiveTrackingScreen> {
  bool isPaused = false;
  bool isFollowMode = true;

  // Placeholder readouts. This screen renders an illustrated map rather than a
  // live one; wiring it to LocationService is a separate task.
  static const _elapsedTime = '00:37:12';
  static const _currentSpeed = '98';
  static const _averageSpeed = '91';
  static const _maxSpeed = '127';
  static const _distance = '142.6';
  static const _movingTime = '1h 32m';
  static const _stoppedTime = '6m';
  static const _elevation = '18';
  static const _gpsAccuracy = '3';

  void _togglePause() {
    triggerHaptic(HapticType.mediumImpact);
    setState(() => isPaused = !isPaused);
  }

  void _toggleFollowMode() {
    triggerHaptic(HapticType.selectionClick);
    setState(() => isFollowMode = !isFollowMode);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: Column(
        children: [
          TrackingTopBar(elapsedTime: _elapsedTime, isPaused: isPaused),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.tight,
                vertical: AppSpacing.tight,
              ),
              child: ClipRRect(
                borderRadius: AppRadii.sheetFullBR,
                child: Stack(
                  children: [
                    const Positioned.fill(child: TrackingMapPlaceholder()),
                    Positioned(
                      top: AppSpacing.buttonCardGap,
                      right: AppSpacing.buttonCardGap,
                      child: Column(
                        children: [
                          MapFloatButton(
                            icon: const Icon(Icons.explore_outlined),
                            tooltip: 'Compass',
                            semanticLabel: 'Reset map orientation',
                            onPressed: () {},
                          ),
                          const SizedBox(height: AppSpacing.tight),
                          MapFloatButton(
                            icon: const Icon(Icons.my_location),
                            tooltip: 'Recenter',
                            semanticLabel: 'Recenter map on current location',
                            onPressed: () {},
                          ),
                          const SizedBox(height: AppSpacing.tight),
                          MapFloatButton(
                            icon: const Icon(Icons.navigation),
                            tooltip: 'Follow mode',
                            semanticLabel: isFollowMode
                                ? 'Follow mode on'
                                : 'Follow mode off',
                            selected: isFollowMode,
                            onPressed: _toggleFollowMode,
                          ),
                          const SizedBox(height: AppSpacing.tight),
                          MapFloatButton(
                            icon: const Icon(Icons.layers_outlined),
                            tooltip: 'Map layers',
                            semanticLabel: 'Change map layers',
                            onPressed: () {},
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
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.buttonCardGap,
            ),
            child: const LiveStatsPanel(
              currentSpeed: _currentSpeed,
              averageSpeed: _averageSpeed,
              maxSpeed: _maxSpeed,
              distance: _distance,
              movingTime: _movingTime,
              stoppedTime: _stoppedTime,
              elevation: _elevation,
              gpsAccuracy: _gpsAccuracy,
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.tight,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SpringButton(
                      onPressed: _togglePause,
                      label: isPaused ? 'Resume' : 'Pause',
                      leadingIcon: Icon(
                        isPaused ? Icons.play_arrow : Icons.pause,
                      ),
                      fullWidth: true,
                      semanticLabel: isPaused
                          ? 'Resume recording'
                          : 'Pause recording',
                    ),
                  ),
                  const SizedBox(width: AppSpacing.buttonCardGap),
                  Expanded(
                    child: SpringButton(
                      onPressed: () {},
                      label: 'Finish',
                      variant: SpringButtonVariant.destructive,
                      leadingIcon: const Icon(Icons.stop),
                      fullWidth: true,
                      semanticLabel: 'Finish and save drive',
                      hapticType: HapticType.heavyImpact,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
