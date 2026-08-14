import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:flutter/material.dart';

/// Recording state pill and elapsed timer at the top of the tracking screen.
class TrackingTopBar extends StatelessWidget {
  const TrackingTopBar({
    super.key,
    required this.elapsedTime,
    this.isPaused = false,
  });

  final String elapsedTime;

  /// Drives the pill between the recording and paused treatments.
  final bool isPaused;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.tight,
          AppSpacing.md,
          AppSpacing.tight,
        ),
        child: Row(
          children: [
            Flexible(child: _StatePill(isPaused: isPaused, colors: colors)),
            const SizedBox(width: AppSpacing.buttonCardGap),
            const Spacer(),
            Semantics(
              label: 'Elapsed time',
              value: elapsedTime,
              excludeSemantics: true,
              child: Text(
                elapsedTime,
                // Was hardcoded black, which disappeared against the dark theme.
                style: AppTypography.monoLarge.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatePill extends StatelessWidget {
  const _StatePill({required this.isPaused, required this.colors});

  final bool isPaused;
  final AppColorsData colors;

  @override
  Widget build(BuildContext context) {
    final accent = isPaused ? colors.warning : colors.recording;
    final label = isPaused ? 'PAUSED' : 'RECORDING';

    return Semantics(
      liveRegion: true,
      label: isPaused ? 'Recording paused' : 'Recording in progress',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.buttonCardGap,
          vertical: AppSpacing.xs + 2,
        ),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.1),
          borderRadius: AppRadii.chipBR,
          border: Border.all(color: accent.withValues(alpha: 0.2)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _StateDot(accent: accent, isPaused: isPaused),
            const SizedBox(width: AppSpacing.tight),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.labelSmall.copyWith(color: accent),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pulses while recording so the state is legible at a glance. Holds steady
/// when paused, and when the user has asked for reduced motion.
class _StateDot extends StatefulWidget {
  const _StateDot({required this.accent, required this.isPaused});

  final Color accent;
  final bool isPaused;

  @override
  State<_StateDot> createState() => _StateDotState();
}

class _StateDotState extends State<_StateDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _syncAnimation() {
    final shouldPulse =
        !widget.isPaused && !MediaQuery.of(context).disableAnimations;

    if (shouldPulse && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!shouldPulse && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    _syncAnimation();

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final glow = 4 + (_controller.value * 6);
        return Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.accent,
            boxShadow: [
              BoxShadow(
                color: widget.accent.withValues(alpha: 0.6),
                blurRadius: glow,
              ),
            ],
          ),
        );
      },
    );
  }
}
