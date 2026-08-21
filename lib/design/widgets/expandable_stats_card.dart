import 'dart:math' as math;
import 'dart:ui';

import 'package:car_tracker/core/map/map_provider.dart' show MapSurface;
import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:flutter/material.dart';

/// Glass card that reveals extra detail when tapped.
///
/// Extracted from the Home stats card so the same interaction and chrome can
/// be reused for completed trips. It owns only the shell — surface, tap
/// handling, reveal animation and chevron. Callers supply the content, which
/// keeps each screen's metrics its own concern.
///
/// Over a map it takes its surface and content colours from what the map is
/// drawing — a pale glass card is unreadable over satellite imagery, and its
/// dark twin disappears into a night map. Away from a map, [isDark] and the
/// original treatment still apply.
///
/// Deliberately not a sheet: no drag gesture and no handle.
class ExpandableStatsCard extends StatefulWidget {
  const ExpandableStatsCard({
    super.key,
    required this.isDark,
    required this.compact,
    required this.expanded,
    this.semanticLabel = 'Trip details',
  });

  final bool isDark;

  /// Always visible.
  final Widget compact;

  /// Revealed on tap.
  final Widget expanded;

  final String semanticLabel;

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
      AppMotion.standard.simulation(from: _controller.value, to: target),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final palette = MapControlPalette.maybeOf(context);

    // Over imagery the glass has to actually carry the contrast, so the
    // decorative gradient and the white rim come off: a translucent wash over
    // a photograph is exactly the case where the numbers vanish. The card
    // keeps its size, radius, blur and layout either way.
    final overImagery = palette?.isOverImagery ?? false;

    final glassBase = palette != null
        ? palette.background
        : isDark
        ? const Color(0xFF172033).withValues(alpha: 0.52)
        : const Color(0xFFEAF4FF).withValues(alpha: 0.22);

    final onMapDark = palette != null && palette.surface != MapSurface.light;

    return Semantics(
      button: true,
      label: widget.semanticLabel,
      hint: _expanded ? 'Collapse details' : 'Expand details',
      child: GestureDetector(
        onTap: _toggleExpanded,
        behavior: HitTestBehavior.opaque,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppRadii.xl),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: Container(
              decoration: BoxDecoration(
                color: glassBase,
                gradient: overImagery
                    ? null
                    : LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: onMapDark || (palette == null && isDark)
                            ? [
                                Colors.white.withValues(alpha: 0.18),
                                const Color(0xFF101827).withValues(alpha: 0.42),
                              ]
                            : [
                                Colors.white.withValues(alpha: 0.60),
                                const Color(0xFFBDD7F4).withValues(alpha: 0.18),
                              ],
                      ),
                borderRadius: BorderRadius.circular(AppRadii.xl),
                border: Border.all(
                  color: palette != null
                      ? palette.border
                      : Colors.white.withValues(alpha: isDark ? 0.22 : 0.72),
                ),
                boxShadow: [
                  BoxShadow(
                    color:
                        palette?.shadow ??
                        const Color(0xFF1E3A5F).withValues(alpha: 0.20),
                    blurRadius: 28,
                    offset: const Offset(0, 14),
                  ),
                  if (!overImagery)
                    BoxShadow(
                      color: Colors.white.withValues(alpha: 0.24),
                      blurRadius: 1,
                      offset: const Offset(0, -1),
                    ),
                ],
              ),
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
                          child: Opacity(opacity: reveal, child: child),
                        ),
                      );
                    },
                    child: widget.expanded,
                  ),
                  _ExpandIndicator(
                    animation: _controller,
                    isDark: isDark,
                    palette: palette,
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
    this.statusColor = Colors.green,
    this.isSecondary = false,
  });

  final String label;
  final String value;
  final bool isDark;
  final IconData icon;

  /// Renders the value beside a coloured dot, for live state readouts.
  final bool isStatus;
  final Color statusColor;

  /// Slightly lighter value weight, used in the expanded section.
  final bool isSecondary;

  @override
  Widget build(BuildContext context) {
    final palette = MapControlPalette.maybeOf(context);

    final valueColor = isStatus
        ? statusColor
        : palette?.foreground ??
              (isDark ? Colors.white : const Color(0xFF1E293B));

    // The label is the first thing to disappear over a busy map: it is the
    // smallest text on the card and the lowest contrast on it.
    final labelColor = palette?.foregroundMuted ?? const Color(0xFF64748B);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: labelColor.withValues(alpha: 0.7)),
        const SizedBox(height: 4),
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.w500,
            color: labelColor,
            letterSpacing: 0.2,
          ),
        ),
        const SizedBox(height: 2),
        if (isStatus)
          Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: statusColor,
                ),
              ),
              const SizedBox(width: 3),
              Flexible(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: valueColor,
                  ),
                ),
              ),
            ],
          )
        else
          Text(
            value,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              fontWeight: isSecondary ? FontWeight.w600 : FontWeight.w700,
              color: valueColor,
            ),
          ),
      ],
    );
  }
}
