import 'dart:math' as math;

import 'package:car_tracker/design/tokens/colors.dart';
import 'package:flutter/material.dart';

/// The Arclo mark: one arc, one node.
///
/// The geometry is the approved Trace icon's, unchanged, and is the same
/// geometry the launcher icons are rasterised from — an arc of radius 58 on a
/// 100-unit artboard, centred at (78, 80), with the node's centre sitting on
/// that same circle rather than beside it. That is what makes the node read as
/// something continuing along the route instead of a dot parked next to it.
///
/// Drawn rather than shipped as an image so it takes the app's own palette:
/// the mark on the splash is the same two colours as the controls on Home,
/// in either theme, at any size, with no second set of assets to keep in step.
class TraceMark extends StatelessWidget {
  const TraceMark({
    super.key,
    this.size = 96,
    this.reveal = 1.0,
    this.trackColor,
    this.nodeColor,
  });

  final double size;

  /// How much of the mark has been drawn, 0 to 1.
  ///
  /// The arc traces from its start, and the node rides exactly one design gap
  /// ahead of the pen — so at 1.0 it lands on the canonical position rather
  /// than being eased there separately.
  final double reveal;

  /// Defaults to the theme's primary text colour, which is what the icon's
  /// navy corresponds to in the app's own palette.
  final Color? trackColor;

  /// Defaults to the theme's brand blue.
  final Color? nodeColor;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _TracePainter(
          reveal: reveal.clamp(0.0, 1.0),
          track: trackColor ?? colors.textPrimary,
          node: nodeColor ?? colors.brand,
        ),
        // The mark is decoration wherever it appears beside the wordmark; the
        // name is already there as real text for a screen reader to read.
        isComplex: false,
      ),
    );
  }
}

class _TracePainter extends CustomPainter {
  const _TracePainter({
    required this.reveal,
    required this.track,
    required this.node,
  });

  final double reveal;
  final Color track;
  final Color node;

  // The artboard, straight from svg/trace-symbol.svg.
  static const double _artboard = 100;
  static const Offset _centre = Offset(78, 80);
  static const double _radius = 58;
  static const double _stroke = 14;
  static const double _nodeRadius = 11.5;

  /// The arc runs from 180° to 248°, and the node sits at 268.7° — one gap of
  /// 20.7° further round the same circle.
  static const double _startDegrees = 180;
  static const double _sweepDegrees = 68;
  static const double _gapDegrees = 20.7;

  /// The arc finishes before the reveal does, leaving the last moments for the
  /// node to settle onto its mark.
  static const double _arcCompletesAt = 0.82;

  static double _rad(double degrees) => degrees * math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / _artboard, size.height / _artboard);

    final drawn = (reveal / _arcCompletesAt).clamp(0.0, 1.0);

    // A round cap on a zero-length arc still paints a dot, which is the right
    // way for the trace to begin — a point that grows into a line.
    final sweep = _sweepDegrees * drawn;

    canvas.drawArc(
      Rect.fromCircle(center: _centre, radius: _radius),
      _rad(_startDegrees),
      _rad(sweep),
      false,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true,
    );

    // The node leads the pen by the design's own gap, so it arrives exactly
    // where the static icon puts it without any separate easing.
    final nodeAngle = _rad(_startDegrees + sweep + _gapDegrees);
    final nodeCentre =
        _centre + Offset(math.cos(nodeAngle), math.sin(nodeAngle)) * _radius;

    // Grows in over the first moments rather than popping into existence.
    final nodeScale = Curves.easeOutBack.transform(
      (reveal / 0.35).clamp(0.0, 1.0),
    );

    canvas.drawCircle(
      nodeCentre,
      _nodeRadius * nodeScale,
      Paint()
        ..color = node
        ..isAntiAlias = true,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(_TracePainter old) =>
      old.reveal != reveal || old.track != track || old.node != node;
}
