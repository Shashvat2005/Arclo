import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The compass dial, and the control that links the map to it.
///
/// Linking is opt-in: by default the map and the compass are independent, so
/// the map does not swing about when the phone is picked up. Tapping the
/// compass links them, and the dial goes translucent to show it.
class CompassWidget extends StatefulWidget {
  const CompassWidget({
    super.key,
    required this.heading,
    this.size = 64,
    this.isLinked = false,
    this.isOverridden = false,
    this.onTap,
  });

  final double heading;
  final double size;

  /// Whether the user has linked the map to the compass.
  final bool isLinked;

  /// Whether movement bearing is currently driving the map instead, which
  /// happens while tracking and outranks the link.
  final bool isOverridden;

  final VoidCallback? onTap;

  @override
  State<CompassWidget> createState() => _CompassWidgetState();
}

class _CompassWidgetState extends State<CompassWidget> {
  /// Dial rotation in degrees, unwrapped so 359° -> 1° animates across 0
  /// instead of spinning the long way around.
  late double _dialAngle = -widget.heading;

  @override
  void didUpdateWidget(covariant CompassWidget oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.heading != widget.heading) {
      final delta = -widget.heading - -oldWidget.heading;
      _dialAngle += (delta + 540) % 360 - 180;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final size = widget.size;

    final dialColor = isDark ? Colors.white70 : Colors.black54;
    final tickColor = isDark
        ? Colors.white.withValues(alpha: 0.35)
        : Colors.black.withValues(alpha: 0.28);

    // Linked reads as lighter: the dial recedes to signal that it is now
    // driving something else rather than sitting there as a readout.
    final linkedOpacity = widget.isLinked ? 0.72 : 1.0;

    final dial = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isDark
            ? const Color(0xFF172033).withValues(alpha: 0.88)
            : Colors.white.withValues(alpha: 0.92),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.15)
              : Colors.black.withValues(alpha: 0.08),
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Rotating dial: ticks + N/E/S/W stay locked to true north.
          TweenAnimationBuilder<double>(
            tween: Tween<double>(end: _dialAngle),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            builder: (context, value, child) => Transform.rotate(
              angle: value * math.pi / 180,
              child: child,
            ),
            child: _CompassDial(
              size: size,
              tickColor: tickColor,
              labelColor: dialColor,
            ),
          ),

          // Fixed indicator: always points to the top of the screen.
          Transform.translate(
            offset: Offset(0, -size * 0.05),
            child: Icon(
              Icons.navigation_rounded,
              size: size * 0.25,
              color: const Color(0xFF2563EB),
            ),
          ),

          // Fixed heading readout.
          Transform.translate(
            offset: Offset(0, size * 0.16),
            child: Text(
              '${widget.heading.round()}°',
              style: TextStyle(
                fontSize: size * 0.115,
                height: 1,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white70 : Colors.black54,
              ),
            ),
          ),
        ],
      ),
    );

    if (widget.onTap == null) return dial;

    return Semantics(
      button: true,
      toggled: widget.isLinked,
      label: widget.isLinked
          ? (widget.isOverridden
                ? 'Compass linked, currently overridden by direction of travel. '
                      'Tap to unlink the map'
                : 'Compass linked to map. Tap to unlink')
          : 'Compass. Tap to link the map to it',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedOpacity(
          opacity: linkedOpacity,
          duration: const Duration(milliseconds: 180),
          child: dial,
        ),
      ),
    );
  }
}

class _CompassDial extends StatelessWidget {
  const _CompassDial({
    required this.size,
    required this.tickColor,
    required this.labelColor,
  });

  final double size;
  final Color tickColor;
  final Color labelColor;

  @override
  Widget build(BuildContext context) {
    final ringRadius = size * 0.29;
    final labelSize = size * 0.135;

    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _TickPainter(color: tickColor),
        child: Stack(
          alignment: Alignment.center,
          children: [
            _label('N', 0, ringRadius, labelSize, const Color(0xFFEF4444)),
            _label('E', 90, ringRadius, labelSize, labelColor),
            _label('S', 180, ringRadius, labelSize, labelColor),
            _label('W', 270, ringRadius, labelSize, labelColor),
          ],
        ),
      ),
    );
  }

  Widget _label(
    String text,
    double angleDegrees,
    double radius,
    double fontSize,
    Color color,
  ) {
    final radians = angleDegrees * math.pi / 180;

    return Transform.translate(
      offset: Offset(radius * math.sin(radians), -radius * math.cos(radians)),
      child: Text(
        text,
        style: TextStyle(
          fontSize: fontSize,
          height: 1,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}

class _TickPainter extends CustomPainter {
  const _TickPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = size.width / 2 - size.width * 0.055;

    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round;

    for (var degrees = 0; degrees < 360; degrees += 30) {
      final isCardinal = degrees % 90 == 0;
      final length = isCardinal ? size.width * 0.065 : size.width * 0.035;

      paint.strokeWidth = isCardinal ? size.width * 0.028 : size.width * 0.018;

      final radians = (degrees - 90) * math.pi / 180;
      final direction = Offset(math.cos(radians), math.sin(radians));

      canvas.drawLine(
        center + direction * outerRadius,
        center + direction * (outerRadius - length),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_TickPainter oldDelegate) => oldDelegate.color != color;
}
