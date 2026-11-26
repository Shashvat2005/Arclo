import 'dart:ui' show ImageFilter;

import 'package:car_tracker/design/tokens/blur.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:flutter/material.dart';

enum GlassWeight {
  control(AppBlur.floatButton, 0.79, 8),
  panel(AppBlur.statCard, 0.86, 16),
  navigation(AppBlur.navBar, 0.58, 16);

  const GlassWeight(this.sigma, this.opacity, this.shadowRadius);

  final double sigma;
  final double opacity;
  final double shadowRadius;
}

/// A floating surface with a bounded backdrop, a tinted fill, and a lit rim.
class LiquidGlassSurface extends StatelessWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    required this.borderRadius,
    this.weight = GlassWeight.control,
    this.tint,
    this.childProvidesBlur = false,
    this.showShadow = true,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final GlassWeight weight;

  /// A map palette can provide its own tint and opacity for legibility.
  final Color? tint;

  /// Lets CupertinoTabBar sample the backdrop without a second filter.
  final bool childProvidesBlur;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    final isNavigation = weight == GlassWeight.navigation;
    // Keep the small tab labels legible over bright map tiles in dark mode.
    final opacity = isNavigation && theme.brightness == Brightness.dark
        ? 0.66
        : weight.opacity;
    final base = tint ?? colors.surfaceBase.withValues(alpha: opacity);
    final solid = AppBlur.reduceTransparencyOf(context);
    final fill = solid ? base.withValues(alpha: 1) : base;
    final dark = fill.computeLuminance() < 0.25;
    final sigma =
        weight.sigma * (theme.platform == TargetPlatform.android ? 0.65 : 1);

    final content = CustomPaint(
      foregroundPainter: _GlassRim(
        radius: borderRadius,
        dark: dark,
        solid: solid,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(color: fill),
        child: solid
            ? child
            : DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Colors.white.withValues(
                        alpha: dark && isNavigation
                            ? 0.06
                            : (dark ? 0.12 : 0.30),
                      ),
                      Colors.transparent,
                      Colors.black.withValues(alpha: dark ? 0.13 : 0.035),
                    ],
                    stops: const [0, 0.56, 1],
                  ),
                ),
                child: child,
              ),
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: showShadow && !solid
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.30 : 0.16),
                  blurRadius: weight.shadowRadius,
                  blurStyle: isNavigation ? BlurStyle.outer : BlurStyle.normal,
                  offset: const Offset(0, 5),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: solid || childProvidesBlur
            ? content
            : BackdropFilter(
                filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                child: content,
              ),
      ),
    );
  }
}

class _GlassRim extends CustomPainter {
  const _GlassRim({
    required this.radius,
    required this.dark,
    required this.solid,
  });

  final BorderRadius radius;
  final bool dark;
  final bool solid;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    if (solid) {
      stroke.color = dark ? Colors.white54 : Colors.black54;
    } else {
      stroke.shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: dark ? 0.48 : 0.84),
          Colors.white.withValues(alpha: dark ? 0.18 : 0.32),
          Colors.black.withValues(alpha: dark ? 0.44 : 0.13),
        ],
        stops: const [0, 0.54, 1],
      ).createShader(rect);
    }
    canvas.drawRRect(radius.toRRect(rect).deflate(0.5), stroke);
  }

  @override
  bool shouldRepaint(_GlassRim oldDelegate) =>
      radius != oldDelegate.radius ||
      dark != oldDelegate.dark ||
      solid != oldDelegate.solid;
}
