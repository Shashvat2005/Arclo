import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:flutter/material.dart';

/// How the user is travelling, in the same segmented language as the
/// Tracker/Navigation selector above it.
///
/// Locked while a trip is recording. The mode configures the GPS filter and
/// the stop detector at the moment a trip starts, so changing it mid-trip
/// would mean one recording measured two different ways — the first half as a
/// drive, the second as a walk, with a single distance at the end that is
/// neither. Disabling says so plainly; a confirmation dialog would only be
/// asking the user to approve an inconsistency.
class TravelModeSelector extends StatelessWidget {
  const TravelModeSelector({
    super.key,
    required this.mode,
    required this.onChanged,
    this.enabled = true,
    this.disabledReason = 'Travel mode cannot change while recording',
  });

  final TravelMode mode;
  final ValueChanged<TravelMode> onChanged;

  /// False while a trip is being recorded.
  final bool enabled;

  /// Announced as the hint on every segment when [enabled] is false, so the
  /// lock is discoverable without sight.
  final String disabledReason;

  @override
  Widget build(BuildContext context) {
    final palette = MapControlPalette.of(context);

    return Semantics(
      // One group, so a screen reader reads four related options rather than
      // four unrelated buttons.
      container: true,
      label: 'Travel mode',
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: palette.background,
          borderRadius: AppRadii.smBR,
          border: Border.all(color: palette.border),
          boxShadow: [
            BoxShadow(
              color: palette.shadow,
              blurRadius: palette.isOverImagery ? 16 : 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final value in TravelMode.values)
              Flexible(
                child: _TravelSegment(
                  mode: value,
                  isSelected: value == mode,
                  enabled: enabled,
                  disabledReason: disabledReason,
                  palette: palette,
                  onTap: () {
                    if (value == mode) return;
                    triggerHaptic(HapticType.selectionClick);
                    onChanged(value);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TravelSegment extends StatelessWidget {
  const _TravelSegment({
    required this.mode,
    required this.isSelected,
    required this.enabled,
    required this.disabledReason,
    required this.palette,
    required this.onTap,
  });

  final TravelMode mode;
  final bool isSelected;
  final bool enabled;
  final String disabledReason;
  final MapControlPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Selection is carried by three things, only one of which is colour: a
    // filled pill, a heavier label, and the semantics flag.
    final foreground = !enabled
        ? palette.disabledForeground
        : isSelected
        ? palette.selectedForeground
        : palette.foregroundMuted;

    return Semantics(
      button: true,
      selected: isSelected,
      enabled: enabled,
      inMutuallyExclusiveGroup: true,
      label: mode.semanticLabel(isSelected: isSelected),
      hint: enabled ? null : disabledReason,
      excludeSemantics: true,
      child: Tooltip(
        message: enabled ? mode.label : disabledReason,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: AppRadii.xsBR,
            onTap: enabled ? onTap : null,
            child: Container(
              constraints: const BoxConstraints(minHeight: 40, minWidth: 54),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: 5,
              ),
              decoration: BoxDecoration(
                color: isSelected
                    ? (enabled
                          ? palette.selectedBackground
                          : palette.selectedBackground.withValues(alpha: 0.55))
                    : Colors.transparent,
                borderRadius: AppRadii.xsBR,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(mode.icon, size: AppSpacing.iconSm, color: foreground),
                  const SizedBox(height: 2),
                  // Scales down rather than overflowing: four segments of
                  // scaled-up labels do not fit across a 320pt phone.
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        mode.shortLabel,
                        maxLines: 1,
                        style: AppTypography.labelSmall.copyWith(
                          fontSize: 10,
                          height: 1.1,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: foreground,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
