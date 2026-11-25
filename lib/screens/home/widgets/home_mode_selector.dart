import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/screens/home/home_mode.dart';
import 'package:flutter/material.dart';

/// Tracker / Navigation, in the app's existing segmented-control language.
///
/// Floats over the map, so it takes its colours from what the map is drawing
/// rather than from the app's theme — the two are independent, and a light
/// app showing satellite imagery still needs a legible control.
class HomeModeSelector extends StatelessWidget {
  const HomeModeSelector({
    super.key,
    required this.mode,
    required this.onChanged,
  });

  final HomeMode mode;
  final ValueChanged<HomeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = MapControlPalette.of(context);

    return Container(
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
          for (final value in HomeMode.selectable)
            Flexible(
              child: _ModeSegment(
                label: value.label,
                isSelected: value == mode,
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
    );
  }
}

class _ModeSegment extends StatelessWidget {
  const _ModeSegment({
    required this.label,
    required this.isSelected,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final MapControlPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: isSelected,
      inMutuallyExclusiveGroup: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: AppRadii.xsBR,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 92),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            decoration: BoxDecoration(
              color: isSelected
                  ? palette.selectedBackground
                  : Colors.transparent,
              borderRadius: AppRadii.xsBR,
            ),
            // Selection is a filled pill and a heavier weight as well as a
            // colour, so it survives being seen without colour.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: AppTypography.labelSmall.copyWith(
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected
                      ? palette.selectedForeground
                      : palette.foregroundMuted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
