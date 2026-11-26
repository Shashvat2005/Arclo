import 'dart:math' as math;

import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets/liquid_glass_surface.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:flutter/material.dart';

/// A touch and keyboard expandable measurement panel for the map and details.
class ExpandableStatsCard extends StatefulWidget {
  const ExpandableStatsCard({
    super.key,
    required this.isDark,
    required this.compact,
    required this.expanded,
    this.semanticLabel = 'Trip details',
    this.footer,
  });

  final bool isDark;

  /// Always visible.
  final Widget compact;

  /// Revealed on tap.
  final Widget expanded;

  final String semanticLabel;
  final Widget? footer;

  @override
  State<ExpandableStatsCard> createState() => _ExpandableStatsCardState();
}

class _ExpandableStatsCardState extends State<ExpandableStatsCard>
    with SingleTickerProviderStateMixin {
  /// Drives the reveal: 0 collapsed, 1 expanded. Bounded, so the spring cannot
  /// push heightFactor/opacity outside their legal range.
  late final AnimationController _controller;
  bool _expanded = false;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      // Overridden by the spring simulation.
      duration: const Duration(milliseconds: 1),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.of(context).disableAnimations;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggleExpanded() {
    setState(() => _expanded = !_expanded);

    final target = _expanded ? 1.0 : 0.0;

    if (_reduceMotion) {
      _controller.value = target;
      return;
    }

    // Critically damped, so the card settles without overshooting. Starting
    // from the current value keeps a mid-flight tap interruptible.
    _controller.animateWith(
      AppMotion.standard.simulation(
        from: _controller.value,
        to: target,
        velocity: _controller.velocity,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final palette = MapControlPalette.maybeOf(context);
    final border = palette?.border ?? colors.borderStrong;
    final shape = RoundedRectangleBorder(
      side: palette == null ? BorderSide(color: border) : BorderSide.none,
      borderRadius: AppRadii.lgBR,
    );

    final card = Material(
      color: palette == null ? colors.surfaceBase : Colors.transparent,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            expanded: _expanded,
            label: widget.semanticLabel,
            hint: _expanded ? 'Collapse details' : 'Expand details',
            onTap: _toggleExpanded,
            child: InkWell(
              onTap: _toggleExpanded,
              excludeFromSemantics: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  widget.compact,
                  AnimatedBuilder(
                    animation: _controller,
                    builder: (context, child) {
                      final reveal = _controller.value.clamp(0.0, 1.0);
                      return ClipRect(
                        child: Align(
                          alignment: Alignment.topCenter,
                          heightFactor: reveal,
                          child: Opacity(
                            opacity: reveal,
                            child: ExcludeSemantics(
                              excluding: !_expanded,
                              child: child,
                            ),
                          ),
                        ),
                      );
                    },
                    child: widget.expanded,
                  ),
                  _ExpandIndicator(
                    animation: _controller,
                    isDark: widget.isDark,
                    palette: palette,
                  ),
                ],
              ),
            ),
          ),
          if (widget.footer case final footer?) ...[
            Divider(height: 1, thickness: 1, color: border),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: footer,
            ),
          ],
        ],
      ),
    );
    if (palette == null) return card;
    return LiquidGlassSurface(
      borderRadius: AppRadii.lgBR,
      weight: GlassWeight.panel,
      tint: palette.background,
      child: card,
    );
  }
}

/// Small chevron that flips as the card opens — the only affordance signalling
/// that the card is tappable.
class _ExpandIndicator extends StatelessWidget {
  const _ExpandIndicator({
    required this.animation,
    required this.isDark,
    this.palette,
  });

  final Animation<double> animation;
  final bool isDark;
  final MapControlPalette? palette;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, child) => Transform.rotate(
          angle: animation.value.clamp(0.0, 1.0) * math.pi,
          child: child,
        ),
        child: Icon(
          Icons.keyboard_arrow_down_rounded,
          size: 16,
          color:
              palette?.foregroundMuted ??
              (isDark ? Colors.white : Colors.black).withValues(alpha: 0.35),
        ),
      ),
    );
  }
}

/// One icon/label/value metric inside an [ExpandableStatsCard].
class StatsCardItem extends StatelessWidget {
  const StatsCardItem({
    super.key,
    required this.label,
    required this.value,
    required this.isDark,
    required this.icon,
    this.isStatus = false,
    this.isSecondary = false,
  });

  final String label;
  final String value;
  final bool isDark;
  final IconData icon;

  /// Renders the value beside a coloured dot, for live state readouts.
  final bool isStatus;

  /// Slightly lighter value weight, used in the expanded section.
  final bool isSecondary;

  @override
  Widget build(BuildContext context) {
    final palette = MapControlPalette.maybeOf(context);
    final colors = isDark ? AppColors.dark : AppColors.light;
    final foreground = palette?.foreground ?? colors.textPrimary;
    final muted = palette?.foregroundMuted ?? colors.textSecondary;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(child: Icon(icon, size: 16, color: muted)),
        const SizedBox(height: AppSpacing.xs),
        Text(
          label,
          textAlign: TextAlign.center,
          style: AppTypography.labelSmall.copyWith(color: muted),
        ),
        const SizedBox(height: AppSpacing.xs),
        Semantics(
          liveRegion: isStatus,
          child: Text(
            value,
            textAlign: TextAlign.center,
            style:
                (isSecondary
                        ? AppTypography.labelMedium
                        : AppTypography.monoSmall)
                    .copyWith(color: foreground),
          ),
        ),
      ],
    );
  }
}
