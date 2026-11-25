import 'package:car_tracker/core/location/route_view.dart';
import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:flutter/material.dart';

/// Which version of the route the map draws.
///
/// Shown only once there is a route to look at — before that it would be a
/// control over nothing. It changes what is drawn and never what is recorded:
/// every usable fix is stored regardless of what this says.
class RouteViewSelector extends StatelessWidget {
  const RouteViewSelector({
    super.key,
    required this.view,
    required this.onChanged,
  });

  final RouteView view;
  final ValueChanged<RouteView> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = MapControlPalette.of(context);

    return Semantics(
      container: true,
      label: 'Route shown',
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
            for (final value in RouteView.values)
              Flexible(
                child: _ViewSegment(
                  view: value,
                  isSelected: value == view,
                  palette: palette,
                  onTap: () {
                    if (value == view) return;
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

class _ViewSegment extends StatelessWidget {
  const _ViewSegment({
    required this.view,
    required this.isSelected,
    required this.palette,
    required this.onTap,
  });

  final RouteView view;
  final bool isSelected;
  final MapControlPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final foreground = isSelected
        ? palette.selectedForeground
        : palette.foregroundMuted;

    return Semantics(
      button: true,
      selected: isSelected,
      inMutuallyExclusiveGroup: true,
      label: view.semanticLabel(isSelected: isSelected),
      hint: view.description,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: view.description,
        child: Material(
          color: isSelected ? palette.selectedBackground : Colors.transparent,
          borderRadius: AppRadii.xsBR,
          child: InkWell(
            borderRadius: AppRadii.xsBR,
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 54),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: 5,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(view.icon, size: AppSpacing.iconSm, color: foreground),
                  const SizedBox(height: 2),
                  // Scales down rather than overflowing, the same way the
                  // control it replaced did at large text sizes.
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        view.label,
                        maxLines: 1,
                        style: AppTypography.labelSmall.copyWith(
                          fontSize: 11,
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
