import 'dart:math' as math;

/// Tick positions and bounds for one chart axis.
class AxisScale {
  const AxisScale({
    required this.min,
    required this.max,
    required this.step,
    required this.ticks,
  });

  final double min;
  final double max;
  final double step;
  final List<double> ticks;

  double get span => (max - min).abs() < 1e-9 ? 1.0 : max - min;

  /// Fraction of the axis, 0 at [min] and 1 at [max].
  double fractionOf(double value) => (value - min) / span;

  /// Formats a tick with only as many decimals as [step] requires, so a 10-unit
  /// step reads "40" rather than "40.00".
  String format(double value) {
    final decimals = step >= 1
        ? 0
        : step >= 0.1
        ? 1
        : 2;
    var text = value.toStringAsFixed(decimals);
    // Avoid "-0" appearing on gradient charts that straddle zero.
    if (double.parse(text) == 0) text = 0.toStringAsFixed(decimals);
    return text;
  }

  static const AxisScale unit = AxisScale(
    min: 0,
    max: 1,
    step: 1,
    ticks: [0, 1],
  );

  // Value equality so the chart's shouldRepaint can tell an unchanged scale
  // from a freshly built but identical one.
  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AxisScale &&
        other.min == min &&
        other.max == max &&
        other.step == step &&
        other.ticks.length == ticks.length;
  }

  @override
  int get hashCode => Object.hash(min, max, step, ticks.length);
}

/// Builds human-friendly axis scales.
///
/// Steps snap to the 1 / 2 / 2.5 / 5 / 10 progression scaled by a power of ten,
/// so labels land on values like 20, 50 or 0.5 instead of whatever the data
/// range divided by the tick count happens to be.
abstract final class ChartAxisScale {
  /// Rounds a rough interval up to the nearest friendly value.
  static double niceStep(double range, int targetTicks) {
    if (!range.isFinite || range <= 0 || targetTicks < 1) return 1;

    final rough = range / targetTicks;
    if (!rough.isFinite || rough <= 0) return 1;

    final exponent = (math.log(rough) / math.ln10).floor();
    final magnitude = math.pow(10, exponent).toDouble();
    final normalized = rough / magnitude;

    final double nice;
    if (normalized <= 1) {
      nice = 1;
    } else if (normalized <= 2) {
      nice = 2;
    } else if (normalized <= 2.5) {
      nice = 2.5;
    } else if (normalized <= 5) {
      nice = 5;
    } else {
      nice = 10;
    }

    final step = nice * magnitude;
    return step.isFinite && step > 0 ? step : 1;
  }

  /// Scale whose bounds are snapped outward to whole steps, so the top and
  /// bottom gridlines carry round numbers. Used for the value axis.
  static AxisScale forValues(
    double dataMin,
    double dataMax, {
    int targetTicks = 5,
  }) {
    if (!dataMin.isFinite || !dataMax.isFinite) return AxisScale.unit;

    var min = math.min(dataMin, dataMax);
    var max = math.max(dataMin, dataMax);

    if ((max - min).abs() < 1e-9) {
      // Flat series: open a window around the value so it draws mid-height.
      final pad = math.max(max.abs() * 0.1, 1.0);
      min -= pad;
      max += pad;
    }

    // Step is derived from the raw range, not a padded one: inflating the range
    // first can tip it into the next step size, and snapping the bounds outward
    // below already supplies the headroom. It also keeps a run that starts at
    // zero from acquiring a negative axis floor.
    final step = niceStep(max - min, targetTicks);
    final start = (min / step).floor() * step;
    final end = (max / step).ceil() * step;
    final count = ((end - start) / step).round().clamp(1, 12);

    return AxisScale(
      min: start,
      max: start + count * step,
      step: step,
      // Index-based so repeated addition cannot drift off the step.
      ticks: List<double>.generate(count + 1, (i) => start + i * step),
    );
  }

  /// Scale that keeps the data's own bounds, placing ticks at friendly values
  /// inside them. Used for the position axis so the line still spans the full
  /// plot width instead of being inset by the rounding.
  static AxisScale forPositions(
    double dataMin,
    double dataMax, {
    int targetTicks = 5,
  }) {
    if (!dataMin.isFinite || !dataMax.isFinite) return AxisScale.unit;

    final min = math.min(dataMin, dataMax);
    final max = math.max(dataMin, dataMax);

    if ((max - min).abs() < 1e-9) {
      return AxisScale(min: min, max: min + 1, step: 1, ticks: [min]);
    }

    final step = niceStep(max - min, targetTicks);
    final first = (min / step).ceil() * step;

    final ticks = <double>[];
    for (var i = 0; i <= 12; i++) {
      final value = first + i * step;
      if (value > max + step * 1e-6) break;
      ticks.add(value);
    }

    return AxisScale(
      min: min,
      max: max,
      step: step,
      ticks: ticks.isEmpty ? [min] : ticks,
    );
  }
}
