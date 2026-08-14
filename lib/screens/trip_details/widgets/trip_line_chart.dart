import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/screens/trip_details/widgets/chart_axis.dart';
import 'package:flutter/material.dart';

/// One plotted point, already in display units.
class ChartPoint {
  const ChartPoint({required this.x, required this.y, required this.label});

  final double x;
  final double y;

  /// Pre-rendered x description for the tooltip, e.g. "12.4 km" or "08:31".
  final String label;
}

/// A downsampled series ready to paint.
class ChartSeries {
  const ChartSeries({
    required this.points,
    required this.unit,
    this.xUnit = '',
    this.xLabel = '',
  });

  final List<ChartPoint> points;

  /// Unit of the plotted value, e.g. "km/h".
  final String unit;

  /// Unit of the horizontal axis, e.g. "km", "min" or "h".
  final String xUnit;

  /// Name of the horizontal axis, e.g. "Distance".
  final String xLabel;

  /// Caption drawn beneath the x ticks, e.g. "Distance (km)".
  String get xCaption {
    if (xLabel.isEmpty) return '';
    return xUnit.isEmpty ? xLabel : '$xLabel ($xUnit)';
  }

  bool get isEmpty => points.length < 2;

  /// Reduces the series to at most [maxPoints] using largest-triangle-three-
  /// buckets, which keeps peaks and troughs that naive stride sampling drops.
  /// A long drive can hold tens of thousands of fixes; painting them all is
  /// both slow and visually indistinguishable from this.
  static List<ChartPoint> downsample(List<ChartPoint> source, int maxPoints) {
    if (source.length <= maxPoints || maxPoints < 3) return source;

    final bucketSize = (source.length - 2) / (maxPoints - 2);
    final result = <ChartPoint>[source.first];
    var previous = source.first;

    for (var i = 0; i < maxPoints - 2; i++) {
      final rangeStart = ((i + 1) * bucketSize).floor() + 1;
      final rangeEnd = math.min(
        ((i + 2) * bucketSize).floor() + 1,
        source.length,
      );

      // Average of the next bucket, used as the third triangle vertex.
      final nextStart = rangeEnd;
      final nextEnd = math.min(
        ((i + 3) * bucketSize).floor() + 1,
        source.length,
      );
      var avgX = 0.0;
      var avgY = 0.0;
      var avgCount = 0;
      for (var j = nextStart; j < nextEnd; j++) {
        avgX += source[j].x;
        avgY += source[j].y;
        avgCount++;
      }
      if (avgCount == 0) {
        avgX = source.last.x;
        avgY = source.last.y;
      } else {
        avgX /= avgCount;
        avgY /= avgCount;
      }

      var bestArea = -1.0;
      var best = source[math.min(rangeStart, source.length - 1)];
      for (var j = rangeStart; j < rangeEnd; j++) {
        final area =
            ((previous.x - avgX) * (source[j].y - previous.y) -
                    (previous.x - source[j].x) * (avgY - previous.y))
                .abs() /
            2;
        if (area > bestArea) {
          bestArea = area;
          best = source[j];
        }
      }

      result.add(best);
      previous = best;
    }

    result.add(source.last);
    return result;
  }
}

/// Interactive line chart with an optional filled area and a scrub indicator.
///
/// Sizes to its parent width and the supplied [height]; it never assumes a
/// fixed width, so it reflows on small and large devices alike.
class TripLineChart extends StatefulWidget {
  const TripLineChart({
    super.key,
    required this.series,
    required this.lineColor,
    this.fill = true,
    this.height = 180,
    this.yAxisLabelBuilder,
    this.showMovingAverage = false,
  });

  final ChartSeries series;
  final Color lineColor;
  final bool fill;
  final double height;

  /// Formats the y-axis gridline labels. Defaults to a rounded integer.
  final String Function(double value)? yAxisLabelBuilder;

  /// Overlays a smoothed trend line.
  final bool showMovingAverage;

  @override
  State<TripLineChart> createState() => _TripLineChartState();
}

class _TripLineChartState extends State<TripLineChart> {
  int? _selectedIndex;

  void _updateSelection(
    Offset localPosition,
    double width,
    double leftGutter,
    AxisScale xScale,
  ) {
    final points = widget.series.points;
    if (points.length < 2) return;

    final usable = width - leftGutter;
    if (usable <= 0) return;

    final ratio = ((localPosition.dx - leftGutter) / usable).clamp(0.0, 1.0);
    final targetX = xScale.min + xScale.span * ratio;

    // Nearest sample on the x-axis, so the readout matches the finger.
    var nearest = 0;
    var nearestDistance = double.infinity;
    for (var i = 0; i < points.length; i++) {
      final distance = (points[i].x - targetX).abs();
      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearest = i;
      }
    }

    if (nearest != _selectedIndex) {
      setState(() => _selectedIndex = nearest);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    if (widget.series.isEmpty) {
      return SizedBox(
        height: widget.height,
        child: Center(
          child: Text(
            'Not enough data to chart',
            style: AppTypography.bodySmall.copyWith(
              color: colors.textTertiary,
            ),
          ),
        ),
      );
    }

    final selected = _selectedIndex;
    final points = widget.series.points;

    var dataMinY = points.first.y;
    var dataMaxY = points.first.y;
    for (final p in points) {
      if (p.y < dataMinY) dataMinY = p.y;
      if (p.y > dataMaxY) dataMaxY = p.y;
    }

    final yScale = ChartAxisScale.forValues(dataMinY, dataMaxY);
    final xScale = ChartAxisScale.forPositions(
      points.first.x,
      points.last.x,
    );

    // Axis labels honour the platform text scale, and the gutters are measured
    // from the scaled glyphs so nothing ever overlaps the plot.
    final textScaler = MediaQuery.textScalerOf(context);
    final labelStyle = AppTypography.labelSmall.copyWith(
      color: colors.textTertiary,
      fontSize: 9,
    );

    final labelHeight = _measure('0', labelStyle, textScaler).height;
    final widestY = yScale.ticks.fold<double>(0, (widest, tick) {
      final text = widget.yAxisLabelBuilder?.call(tick) ?? yScale.format(tick);
      final width = _measure(text, labelStyle, textScaler).width;
      return width > widest ? width : widest;
    });

    final caption = widget.series.xCaption;
    final captionHeight = caption.isEmpty
        ? 0.0
        : _measure(caption, labelStyle, textScaler).height + 2;

    final leftGutter = widestY + 8;
    final bottomExtent = labelHeight + 4 + captionHeight;

    // Keep the plot from being squeezed by very large text; only then does the
    // widget grow past its requested height.
    final totalHeight = math.max(widget.height, 96 + bottomExtent);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ChartReadout(
          series: widget.series,
          index: selected,
          lineColor: widget.lineColor,
        ),
        const SizedBox(height: AppSpacing.tight),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) =>
                  _updateSelection(d.localPosition, width, leftGutter, xScale),
              onHorizontalDragStart: (d) =>
                  _updateSelection(d.localPosition, width, leftGutter, xScale),
              onHorizontalDragUpdate: (d) =>
                  _updateSelection(d.localPosition, width, leftGutter, xScale),
              onHorizontalDragEnd: (_) => setState(() => _selectedIndex = null),
              onHorizontalDragCancel: () =>
                  setState(() => _selectedIndex = null),
              child: SizedBox(
                height: totalHeight,
                width: width,
                child: CustomPaint(
                  painter: _TripChartPainter(
                    series: widget.series,
                    lineColor: widget.lineColor,
                    gridColor: colors.border,
                    labelStyle: labelStyle,
                    fill: widget.fill,
                    selectedIndex: selected,
                    yAxisLabelBuilder: widget.yAxisLabelBuilder,
                    showMovingAverage: widget.showMovingAverage,
                    textDirection: Directionality.of(context),
                    textScaler: textScaler,
                    xScale: xScale,
                    yScale: yScale,
                    leftGutter: leftGutter,
                    bottomExtent: bottomExtent,
                    caption: caption,
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  static Size _measure(String text, TextStyle style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    return painter.size;
  }
}

/// Value readout above the chart. Shows the trip max until the user scrubs.
class _ChartReadout extends StatelessWidget {
  const _ChartReadout({
    required this.series,
    required this.index,
    required this.lineColor,
  });

  final ChartSeries series;
  final int? index;
  final Color lineColor;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final points = series.points;
    final selected = index != null && index! < points.length
        ? points[index!]
        : null;

    final value = selected?.y ?? points.map((p) => p.y).reduce(math.max);
    final caption = selected != null ? selected.label : 'Peak';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          value.toStringAsFixed(value.abs() >= 100 ? 0 : 1),
          style: AppTypography.displaySmall.copyWith(color: colors.textPrimary),
        ),
        const SizedBox(width: AppSpacing.xs),
        Text(
          series.unit,
          style: AppTypography.labelMedium.copyWith(
            color: colors.textTertiary,
          ),
        ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.tight,
            vertical: 3,
          ),
          decoration: BoxDecoration(
            color: lineColor.withValues(alpha: 0.12),
            borderRadius: AppRadii.xsBR,
          ),
          child: Text(
            caption,
            style: AppTypography.labelSmall.copyWith(color: lineColor),
          ),
        ),
      ],
    );
  }
}

class _TripChartPainter extends CustomPainter {
  _TripChartPainter({
    required this.series,
    required this.lineColor,
    required this.gridColor,
    required this.labelStyle,
    required this.fill,
    required this.selectedIndex,
    required this.yAxisLabelBuilder,
    required this.showMovingAverage,
    required this.textDirection,
    required this.textScaler,
    required this.xScale,
    required this.yScale,
    required this.leftGutter,
    required this.bottomExtent,
    required this.caption,
  });

  final ChartSeries series;
  final Color lineColor;
  final Color gridColor;
  final TextStyle labelStyle;
  final bool fill;
  final int? selectedIndex;
  final String Function(double value)? yAxisLabelBuilder;
  final bool showMovingAverage;
  final TextDirection textDirection;
  final TextScaler textScaler;

  /// Horizontal scale; bounds match the data so the line spans the plot.
  final AxisScale xScale;

  /// Vertical scale; bounds are snapped to whole steps for round labels.
  final AxisScale yScale;

  final double leftGutter;

  /// Height reserved below the plot for x tick labels and the caption.
  final double bottomExtent;
  final String caption;

  @override
  void paint(Canvas canvas, Size size) {
    final points = series.points;
    if (points.length < 2) return;

    final plotWidth = size.width - leftGutter;
    final plotHeight = size.height - bottomExtent;
    if (plotWidth <= 0 || plotHeight <= 0) return;

    Offset toCanvas(ChartPoint p) => Offset(
      leftGutter + xScale.fractionOf(p.x) * plotWidth,
      plotHeight - yScale.fractionOf(p.y) * plotHeight,
    );

    _paintGrid(canvas, plotWidth, plotHeight);
    _paintXAxis(canvas, plotWidth, plotHeight, size.width);

    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final offset = toCanvas(points[i]);
      if (i == 0) {
        path.moveTo(offset.dx, offset.dy);
      } else {
        path.lineTo(offset.dx, offset.dy);
      }
    }

    if (fill) {
      final fillPath = Path.from(path)
        ..lineTo(leftGutter + plotWidth, plotHeight)
        ..lineTo(leftGutter, plotHeight)
        ..close();

      canvas.drawPath(
        fillPath,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, 0),
            Offset(0, plotHeight),
            [
              lineColor.withValues(alpha: 0.26),
              lineColor.withValues(alpha: 0.02),
            ],
          ),
      );
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    if (showMovingAverage) {
      _paintMovingAverage(canvas, points, toCanvas);
    }

    final index = selectedIndex;
    if (index != null && index >= 0 && index < points.length) {
      final offset = toCanvas(points[index]);

      canvas.drawLine(
        Offset(offset.dx, 0),
        Offset(offset.dx, plotHeight),
        Paint()
          ..color = lineColor.withValues(alpha: 0.35)
          ..strokeWidth = 1,
      );
      canvas.drawCircle(offset, 5, Paint()..color = lineColor);
      canvas.drawCircle(
        offset,
        2.5,
        Paint()..color = const Color(0xFFFFFFFF),
      );
    }
  }

  void _paintMovingAverage(
    Canvas canvas,
    List<ChartPoint> points,
    Offset Function(ChartPoint) toCanvas,
  ) {
    const window = 9;
    if (points.length < window) return;

    final half = window ~/ 2;
    final path = Path();

    for (var i = 0; i < points.length; i++) {
      final start = math.max(0, i - half);
      final end = math.min(points.length - 1, i + half);
      var sum = 0.0;
      for (var j = start; j <= end; j++) {
        sum += points[j].y;
      }
      final averaged = ChartPoint(
        x: points[i].x,
        y: sum / (end - start + 1),
        label: points[i].label,
      );
      final offset = toCanvas(averaged);
      if (i == 0) {
        path.moveTo(offset.dx, offset.dy);
      } else {
        path.lineTo(offset.dx, offset.dy);
      }
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  TextPainter _label(String text) {
    return TextPainter(
      text: TextSpan(text: text, style: labelStyle),
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
  }

  /// Horizontal gridlines with a value label per tick.
  void _paintGrid(Canvas canvas, double plotWidth, double plotHeight) {
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;

    for (final tick in yScale.ticks) {
      final y = plotHeight - yScale.fractionOf(tick) * plotHeight;
      if (y < -0.5 || y > plotHeight + 0.5) continue;

      canvas.drawLine(
        Offset(leftGutter, y),
        Offset(leftGutter + plotWidth, y),
        gridPaint,
      );

      final painter = _label(
        yAxisLabelBuilder?.call(tick) ?? yScale.format(tick),
      );
      painter.paint(
        canvas,
        Offset(leftGutter - 6 - painter.width, y - painter.height / 2),
      );
    }
  }

  /// Baseline plus a value label per tick, nudged inward at the extremes so
  /// the first and last never bleed past the plot.
  void _paintXAxis(
    Canvas canvas,
    double plotWidth,
    double plotHeight,
    double totalWidth,
  ) {
    final axisPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;

    canvas.drawLine(
      Offset(leftGutter, plotHeight),
      Offset(leftGutter + plotWidth, plotHeight),
      axisPaint,
    );

    final labelTop = plotHeight + 4;
    var lastRight = double.negativeInfinity;

    for (final tick in xScale.ticks) {
      final x = leftGutter + xScale.fractionOf(tick) * plotWidth;
      if (x < leftGutter - 0.5 || x > leftGutter + plotWidth + 0.5) continue;

      // Tick mark on the baseline.
      canvas.drawLine(
        Offset(x, plotHeight),
        Offset(x, plotHeight + 3),
        axisPaint,
      );

      final painter = _label(xScale.format(tick));
      var left = x - painter.width / 2;
      left = left.clamp(leftGutter, totalWidth - painter.width);

      // Skip a label that would collide with the previous one, which happens
      // when text is scaled up on a narrow screen.
      if (left < lastRight + 6) continue;
      lastRight = left + painter.width;

      painter.paint(canvas, Offset(left, labelTop));
    }

    if (caption.isEmpty) return;

    final captionPainter = _label(caption);
    captionPainter.paint(
      canvas,
      Offset(
        leftGutter + (plotWidth - captionPainter.width) / 2,
        labelTop + captionPainter.height + 2,
      ),
    );
  }

  @override
  bool shouldRepaint(_TripChartPainter oldDelegate) {
    return oldDelegate.series != series ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.showMovingAverage != showMovingAverage ||
        oldDelegate.xScale != xScale ||
        oldDelegate.yScale != yScale ||
        oldDelegate.leftGutter != leftGutter ||
        oldDelegate.bottomExtent != bottomExtent ||
        oldDelegate.caption != caption ||
        oldDelegate.labelStyle != labelStyle;
  }
}
