import 'package:car_tracker/screens/trip_details/widgets/chart_axis.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('niceStep', () {
    test('snaps to the 1/2/2.5/5/10 progression', () {
      expect(ChartAxisScale.niceStep(100, 5), 20);
      expect(ChartAxisScale.niceStep(50, 5), 10);
      expect(ChartAxisScale.niceStep(10, 5), 2);
      expect(ChartAxisScale.niceStep(1, 5), 0.2);
      expect(ChartAxisScale.niceStep(1000, 5), 200);
    });

    test('never returns zero or a non-finite step', () {
      expect(ChartAxisScale.niceStep(0, 5), 1);
      expect(ChartAxisScale.niceStep(-10, 5), 1);
      expect(ChartAxisScale.niceStep(double.nan, 5), 1);
      expect(ChartAxisScale.niceStep(double.infinity, 5), 1);
    });
  });

  group('forValues', () {
    test('produces round bounds and 4-7 ticks for a speed range', () {
      final scale = ChartAxisScale.forValues(0, 118);

      expect(scale.min, 0);
      expect(scale.max % scale.step, 0);
      expect(scale.max, greaterThanOrEqualTo(118));
      expect(scale.ticks.length, inInclusiveRange(4, 7));
      // Every tick is a whole multiple of the step.
      for (final tick in scale.ticks) {
        expect((tick / scale.step) % 1, closeTo(0, 1e-9));
      }
    });

    test('handles an elevation band that does not start at zero', () {
      final scale = ChartAxisScale.forValues(102, 154);

      expect(scale.min, lessThanOrEqualTo(102));
      expect(scale.max, greaterThanOrEqualTo(154));
      expect(scale.ticks.first, scale.min);
      expect(scale.ticks.last, scale.max);
    });

    test('handles negative gradient ranges spanning zero', () {
      final scale = ChartAxisScale.forValues(-8.4, 6.2);

      expect(scale.min, lessThanOrEqualTo(-8.4));
      expect(scale.max, greaterThanOrEqualTo(6.2));
      expect(scale.ticks.any((t) => t == 0), isTrue);
    });

    test('opens a window around a flat series instead of collapsing', () {
      final scale = ChartAxisScale.forValues(50, 50);

      expect(scale.min, lessThan(50));
      expect(scale.max, greaterThan(50));
      expect(scale.span, greaterThan(0));
      expect(scale.ticks.length, greaterThanOrEqualTo(2));
    });

    test('falls back to a unit scale on non-finite input', () {
      expect(ChartAxisScale.forValues(double.nan, 10), AxisScale.unit);
      expect(ChartAxisScale.forValues(0, double.infinity), AxisScale.unit);
    });

    test('fractionOf maps bounds to 0 and 1', () {
      final scale = ChartAxisScale.forValues(0, 100);

      expect(scale.fractionOf(scale.min), 0);
      expect(scale.fractionOf(scale.max), 1);
    });
  });

  group('forPositions', () {
    test('keeps the data bounds so the line spans the plot', () {
      final scale = ChartAxisScale.forPositions(0, 42.7);

      expect(scale.min, 0);
      expect(scale.max, 42.7);
    });

    test('places ticks at friendly values inside the range', () {
      final scale = ChartAxisScale.forPositions(0, 42.7);

      expect(scale.ticks.length, inInclusiveRange(3, 7));
      for (final tick in scale.ticks) {
        expect(tick, greaterThanOrEqualTo(scale.min));
        expect(tick, lessThanOrEqualTo(scale.max));
        expect((tick / scale.step) % 1, closeTo(0, 1e-9));
      }
    });

    test('handles a range that does not start at zero', () {
      final scale = ChartAxisScale.forPositions(12.5, 38.2);

      expect(scale.ticks.first, greaterThanOrEqualTo(12.5));
      expect(scale.ticks.last, lessThanOrEqualTo(38.2));
    });

    test('degenerate range still yields a usable scale', () {
      final scale = ChartAxisScale.forPositions(5, 5);

      expect(scale.span, greaterThan(0));
      expect(scale.ticks, isNotEmpty);
      expect(scale.fractionOf(5).isFinite, isTrue);
    });
  });

  group('format', () {
    test('uses no decimals for whole steps', () {
      const scale = AxisScale(min: 0, max: 100, step: 20, ticks: []);

      expect(scale.format(40), '40');
      expect(scale.format(0), '0');
    });

    test('uses one decimal for sub-unit steps', () {
      const scale = AxisScale(min: 0, max: 2, step: 0.5, ticks: []);

      expect(scale.format(1.5), '1.5');
    });

    test('never renders a negative zero', () {
      const scale = AxisScale(min: -5, max: 5, step: 1, ticks: []);

      expect(scale.format(-0.0), '0');
    });
  });
}
