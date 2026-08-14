import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/widgets.dart';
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
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            Expanded(
              child: SpringButton(
                onPressed: onStart,
                label: 'Start',
                enabled: !isTracking,
                leadingIcon: const Icon(Icons.play_arrow_rounded),
                fullWidth: true,
                semanticLabel: 'Start tracking',
                hapticType: HapticType.mediumImpact,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: SpringButton(
                onPressed: onStop,
                label: 'Stop',
                variant: SpringButtonVariant.destructive,
                enabled: isTracking,
                leadingIcon: const Icon(Icons.stop_rounded),
                fullWidth: true,
                semanticLabel: 'Stop tracking and export',
                hapticType: HapticType.heavyImpact,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
