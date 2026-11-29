import 'dart:ui' show SemanticsAction;

import 'package:car_tracker/design/widgets/value_wheel.dart';
import 'package:car_tracker/models/metric_definition.dart';
import 'package:car_tracker/models/recorded_stop.dart';
import 'package:car_tracker/models/trip_analysis.dart';
import 'package:car_tracker/screens/settings/widgets/tracking_section.dart';
import 'package:car_tracker/screens/trip_details/widgets/metric_info.dart';
import 'package:car_tracker/screens/trip_details/widgets/stop_list.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:car_tracker/services/trip/stop_detector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime t0 = DateTime.utc(2026, 8, 14, 14, 0, 0);

TripStop stop({
  int startMinute = 0,
  int lengthMinutes = 12,
  double? accuracy = 6.4,
  int? samples = 120,
}) {
  return TripStop.fromRecorded(
    RecordedStop(
      id: 1,
      tripId: 1,
      startTime: t0.add(Duration(minutes: startMinute)),
      endTime: t0.add(Duration(minutes: startMinute + lengthMinutes)),
      latitude: 25.20481,
      longitude: 55.27078,
      horizontalAccuracy: accuracy ?? 0,
      averageAccuracy: 9.2,
      sampleCount: samples ?? 0,
    ),
  );
}

Future<void> pump(
  WidgetTester tester,
  Widget child, {
  double scale = 1.0,
  Brightness brightness = Brightness.light,
}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      builder: (context, built) => MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: built!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(padding: const EdgeInsets.all(16), child: child),
        ),
      ),
    ),
  );
}

void main() {
  group('stop rows', () {
    testWidgets('show the position, duration and window', (tester) async {
      await pump(tester, StopRow(index: 3, stop: stop(), onTap: () {}));

      expect(find.text('3'), findsOneWidget);
      expect(find.text('12m 00s'), findsOneWidget);
      expect(find.textContaining('2:00 PM'), findsOneWidget);
      expect(find.textContaining('2:12 PM'), findsOneWidget);
    });

    testWidgets('read aloud as a stop, not as a pile of numbers', (
      tester,
    ) async {
      await pump(tester, StopRow(index: 2, stop: stop(), onTap: () {}));

      expect(
        find.bySemanticsLabel(RegExp('Stop 2, 12 minutes')),
        findsOneWidget,
      );
    });

    testWidgets('are tappable', (tester) async {
      var taps = 0;
      await pump(tester, StopRow(index: 1, stop: stop(), onTap: () => taps++));

      await tester.tap(find.byType(StopRow));
      await tester.pumpAndSettle();

      expect(taps, 1);
    });

    for (final scale in [1.3, 2.0]) {
      testWidgets('do not overflow at ${scale}x', (tester) async {
        await pump(
          tester,
          Column(
            children: [
              for (var i = 1; i <= 3; i++)
                StopRow(index: i, stop: stop(), onTap: () {}),
            ],
          ),
          scale: scale,
        );

        expect(tester.takeException(), isNull);
      });
    }

    for (final brightness in Brightness.values) {
      testWidgets('render in ${brightness.name} mode', (tester) async {
        await pump(
          tester,
          StopRow(index: 1, stop: stop(), onTap: () {}),
          brightness: brightness,
        );

        expect(tester.takeException(), isNull);
        expect(find.byType(StopRow), findsOneWidget);
      });
    }
  });

  group('stop detail', () {
    Future<void> open(WidgetTester tester, {double scale = 1.0}) async {
      await pump(
        tester,
        Builder(
          builder: (context) => StopRow(
            index: 1,
            stop: stop(),
            onTap: () => showStopDetail(context, index: 1, stop: stop()),
          ),
        ),
        scale: scale,
      );

      await tester.tap(find.byType(StopRow));
      await tester.pumpAndSettle();
    }

    testWidgets('shows duration, window, coordinates and accuracy', (
      tester,
    ) async {
      await open(tester);

      expect(find.text('Stop 1'), findsOneWidget);
      expect(find.text('Duration'), findsOneWidget);
      expect(find.text('Started'), findsOneWidget);
      expect(find.text('Ended'), findsOneWidget);
      expect(find.text('Coordinates'), findsOneWidget);
      expect(find.text('Accuracy'), findsOneWidget);
      expect(find.text('Fixes observed'), findsOneWidget);
    });

    testWidgets('explains what a stop duration is', (tester) async {
      await open(tester);

      await tester.tap(find.byType(MetricInfoButton).first);
      await tester.pumpAndSettle();

      expect(
        find.text(MetricDefinitions.of(MetricId.stopDuration).description),
        findsOneWidget,
      );
    });

    testWidgets('hides accuracy for a stop that has none', (tester) async {
      // A stop reconstructed from an old route knows nothing about accuracy,
      // and must not print a zero as though it did.
      await pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showStopDetail(
              context,
              index: 1,
              stop: TripStop(
                start: t0,
                end: t0.add(const Duration(minutes: 5)),
                position: stop().position,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Accuracy'), findsNothing);
      expect(find.text('Fixes observed'), findsNothing);
      expect(find.text('Duration'), findsOneWidget);
    });

    for (final scale in [1.3, 2.0]) {
      testWidgets('does not overflow at ${scale}x', (tester) async {
        await open(tester, scale: scale);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('stop analysis summary', () {
    test('averages over the stops it lists', () {
      final analysis = StopAnalysis(
        stops: [
          stop(startMinute: 0, lengthMinutes: 10),
          stop(startMinute: 30, lengthMinutes: 20),
        ],
        totalStopped: const Duration(minutes: 30),
        source: StopSource.recorded,
        threshold: const Duration(minutes: 2),
      );

      expect(analysis.count, 2);
      expect(analysis.longest, const Duration(minutes: 20));
      expect(analysis.average, const Duration(minutes: 15));
    });

    test('an empty analysis reports zeros, not division by zero', () {
      expect(StopAnalysis.empty.average, Duration.zero);
      expect(StopAnalysis.empty.longest, Duration.zero);
      expect(StopAnalysis.empty.count, 0);
    });
  });

  testWidgets('tracking settings can apply either preset and fine-tune it', (
    tester,
  ) async {
    final settings = TrackingSettingsService.instance;
    addTearDown(() => settings.applyPreset(TrackingPreset.car));
    await pump(tester, const TrackingSection());
    await tester.pumpAndSettle();

    final row = find.text('Tracking Preset');
    final movement = find.byKey(TrackingSection.minMovementSliderKey);
    final accuracy = find.byKey(TrackingSection.maxAccuracySliderKey);
    final threshold = find.byKey(TrackingSection.stopThresholdSliderKey);

    void expectCentered(Finder wheel, String value) {
      final label = find.descendant(of: wheel, matching: find.text(value));
      expect(label, findsOneWidget);
      expect(
        tester.getCenter(label).dx,
        closeTo(tester.getCenter(wheel).dx, 2),
      );
    }

    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Walk'));
    await tester.pumpAndSettle();
    expect(find.text('Walk'), findsOneWidget);
    expect(find.text('Balanced'), findsOneWidget);
    expectCentered(movement, '3 m');
    expectCentered(accuracy, '15 m');
    expectCentered(threshold, '1 min');

    await tester.ensureVisible(movement);
    await tester.drag(movement, const Offset(-100, 0));
    await tester.pumpAndSettle();
    expect(find.text('Custom'), findsOneWidget);

    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Car'));
    await tester.pumpAndSettle();
    expect(find.text('Car'), findsOneWidget);
    expect(find.text('Navigation'), findsOneWidget);
    expectCentered(movement, '5 m');
    expectCentered(accuracy, '20 m');
    expectCentered(threshold, '2 min');
  });

  group('the stop threshold wheel', () {
    testWidgets('ticks during a swipe and commits once after settling', (
      tester,
    ) async {
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final changes = <double>[];
      final commits = <double>[];
      var value = 5.0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ValueWheel(
                label: 'Test detents',
                value: value,
                min: 0,
                max: 10,
                divisions: 10,
                formatValue: (value) => '${value.round()} m',
                onChanged: (next) {
                  changes.add(next);
                  setState(() => value = next);
                },
                onChangeEnd: commits.add,
              ),
            ),
          ),
        ),
      );
      final wheel = find.byType(ValueWheel);
      final gesture = await tester.startGesture(tester.getCenter(wheel));
      await gesture.moveBy(const Offset(-32, 0));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.moveBy(const Offset(-180, 0));
      await tester.pump();
      expect(changes, isNotEmpty);
      expect(commits, isEmpty);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(commits, [changes.last]);
      expect(
        calls.where(
          (call) => call.arguments == 'HapticFeedbackType.selectionClick',
        ),
        hasLength(changes.length),
      );
      expect(
        calls.where((call) => call.arguments == 'SystemSoundType.click'),
        hasLength(changes.length),
      );
      final semantics = tester.ensureSemantics();
      try {
        await tester.pump();
        final node = tester.getSemantics(find.bySemanticsLabel('Test detents'));
        expect(node.value, '${commits.single.round()} m');
        expect(
          node.getSemanticsData().hasAction(SemanticsAction.decrease),
          isTrue,
        );
      } finally {
        semantics.dispose();
      }

      final adjacent = (commits.single - 1).round();
      await tester.tap(find.text('$adjacent m'));
      await tester.pumpAndSettle();
      expect(commits.last, adjacent.toDouble());
    });

    testWidgets('shows the current value beside a wheel', (tester) async {
      await pump(tester, const TrackingSection());
      await tester.pumpAndSettle();

      // The section falls back to the default when the store is unavailable,
      // which is what a widget test gets.
      expect(find.text('Automatic Stops'), findsOneWidget);
      expect(
        find.text('Stationary periods longer than this are recorded as stops.'),
        findsOneWidget,
      );
      expect(
        find.byKey(TrackingSection.stopThresholdSliderKey),
        findsOneWidget,
      );
      expect(find.text('2 min'), findsWidgets);
    });

    testWidgets('labels the ends of the range', (tester) async {
      await pump(tester, const TrackingSection());
      await tester.pumpAndSettle();

      expect(find.text('30 sec'), findsWidgets);
      expect(find.text('1 hr'), findsWidgets);
    });

    testWidgets('spans 30 seconds to an hour', (tester) async {
      await pump(tester, const TrackingSection());
      await tester.pumpAndSettle();

      final slider = tester.widget<ValueWheel>(
        find.byKey(TrackingSection.stopThresholdSliderKey),
      );
      final options = TrackingSettingsService.options;

      expect(slider.min, 0);
      expect(slider.max, (options.length - 1).toDouble());
      expect(slider.divisions, options.length - 1);
      expect(options.first, const Duration(seconds: 30));
      expect(options.last, const Duration(hours: 1));
      // The default sits on a step, so the wheel opens exactly on it.
      expect(
        options[slider.value.round()],
        StopDetector.defaultMinimumStopDuration,
      );
    });

    testWidgets('dragging updates the shown value and the stored threshold', (
      tester,
    ) async {
      final settings = TrackingSettingsService.instance;
      addTearDown(
        () =>
            settings.saveStopThreshold(StopDetector.defaultMinimumStopDuration),
      );

      await pump(tester, const TrackingSection());
      await tester.pumpAndSettle();

      expect(find.text('2 min'), findsWidgets);

      await tester.drag(
        find.byKey(TrackingSection.stopThresholdSliderKey),
        const Offset(-400, 0),
      );
      await tester.pumpAndSettle();

      // Swiping left advances to longer durations.
      final chosen = settings.cachedStopThreshold;
      expect(chosen, greaterThan(StopDetector.defaultMinimumStopDuration));
      expect(chosen, lessThanOrEqualTo(StopDetector.maximumConfigurable));

      expect(find.text(TrackingSettingsService.describe(chosen)), findsWidgets);
    });

    testWidgets('dragging to the far end selects an hour, not beyond', (
      tester,
    ) async {
      final settings = TrackingSettingsService.instance;
      addTearDown(
        () =>
            settings.saveStopThreshold(StopDetector.defaultMinimumStopDuration),
      );

      await pump(tester, const TrackingSection());
      await tester.pumpAndSettle();

      await tester.drag(
        find.byKey(TrackingSection.stopThresholdSliderKey),
        const Offset(-5000, 0),
      );
      await tester.pumpAndSettle();

      expect(settings.cachedStopThreshold, const Duration(hours: 1));
      expect(find.text('1 hr'), findsWidgets); // the value and the bound
    });

    testWidgets('dragging to the near end selects 30 seconds, not zero', (
      tester,
    ) async {
      final settings = TrackingSettingsService.instance;
      addTearDown(
        () =>
            settings.saveStopThreshold(StopDetector.defaultMinimumStopDuration),
      );

      await pump(tester, const TrackingSection());
      await tester.pumpAndSettle();

      await tester.drag(
        find.byKey(TrackingSection.stopThresholdSliderKey),
        const Offset(5000, 0),
      );
      await tester.pumpAndSettle();

      expect(settings.cachedStopThreshold, const Duration(seconds: 30));
      expect(find.text('30 sec'), findsWidgets);
    });

    testWidgets('announces itself with its value', (tester) async {
      await pump(tester, const TrackingSection());
      await tester.pumpAndSettle();

      final slider = tester.widget<ValueWheel>(
        find.byKey(TrackingSection.stopThresholdSliderKey),
      );

      expect(slider.formatValue(slider.value), '2 min');
      expect(slider.formatValue(0), '30 sec');
      expect(
        slider.formatValue(
          (TrackingSettingsService.options.length - 1).toDouble(),
        ),
        '1 hr',
      );
    });

    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('does not overflow at ${scale}x', (tester) async {
        await pump(tester, const TrackingSection(), scale: scale);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(TrackingSection.stopThresholdSliderKey),
          findsOneWidget,
        );
        // The value stays readable, not clipped away.
        expect(find.text('2 min'), findsWidgets);
      });
    }

    test(
      'the steps run from 30 seconds to an hour and include the default',
      () {
        final options = TrackingSettingsService.options;

        expect(options.first, StopDetector.minimumConfigurable);
        expect(options.last, StopDetector.maximumConfigurable);
        expect(options.first, const Duration(seconds: 30));
        expect(options.last, const Duration(hours: 1));
        expect(options, contains(StopDetector.defaultMinimumStopDuration));

        // Strictly increasing, so a slider index maps to one duration.
        for (var i = 1; i < options.length; i++) {
          expect(options[i], greaterThan(options[i - 1]));
        }
      },
    );

    test(
      'granularity is fine where it matters and coarse where it does not',
      () {
        Duration gapAfter(Duration value) {
          final index = TrackingSettingsService.options.indexOf(value);
          return TrackingSettingsService.options[index + 1] - value;
        }

        expect(
          gapAfter(const Duration(seconds: 30)),
          const Duration(seconds: 30),
        );
        expect(
          gapAfter(const Duration(minutes: 6)),
          const Duration(minutes: 1),
        );
        expect(
          gapAfter(const Duration(minutes: 20)),
          const Duration(minutes: 5),
        );
      },
    );

    test('a stored value off the steps snaps to the nearest one', () {
      final options = TrackingSettingsService.options;

      expect(
        options[TrackingSettingsService.indexOf(const Duration(seconds: 44))],
        const Duration(seconds: 30),
      );
      expect(
        options[TrackingSettingsService.indexOf(const Duration(seconds: 46))],
        const Duration(minutes: 1),
      );
      expect(
        options[TrackingSettingsService.indexOf(const Duration(minutes: 7))],
        const Duration(minutes: 7),
      );
      // Out of range values clamp first, so an index is always valid.
      expect(
        options[TrackingSettingsService.indexOf(Duration.zero)],
        const Duration(seconds: 30),
      );
      expect(
        options[TrackingSettingsService.indexOf(const Duration(hours: 9))],
        const Duration(hours: 1),
      );
    });

    test('a threshold outside the range is clamped, never zero', () {
      expect(
        TrackingSettingsService.clampThreshold(Duration.zero),
        StopDetector.minimumConfigurable,
      );
      expect(
        TrackingSettingsService.clampThreshold(const Duration(seconds: 1)),
        StopDetector.minimumConfigurable,
      );
      expect(
        TrackingSettingsService.clampThreshold(const Duration(hours: 5)),
        StopDetector.maximumConfigurable,
      );
      expect(
        TrackingSettingsService.clampThreshold(const Duration(minutes: 3)),
        const Duration(minutes: 3),
      );
    });

    test('values read as durations, never as raw seconds', () {
      final cases = <Duration, String>{
        const Duration(seconds: 30): '30 sec',
        const Duration(seconds: 45): '45 sec',
        const Duration(minutes: 1): '1 min',
        const Duration(seconds: 90): '1 min 30 sec',
        const Duration(minutes: 2): '2 min',
        const Duration(minutes: 5): '5 min',
        const Duration(minutes: 10): '10 min',
        const Duration(minutes: 30): '30 min',
        const Duration(hours: 1): '1 hr',
      };

      cases.forEach((duration, expected) {
        expect(TrackingSettingsService.describe(duration), expected);
      });

      // Nothing on the slider is ever shown as a raw second count above a
      // minute: "120 seconds" and "3600 seconds" must never appear.
      for (final option in TrackingSettingsService.options) {
        final text = TrackingSettingsService.describe(option);
        expect(text, isNot(contains('econd')));
        if (option.inSeconds >= 60) {
          expect(text, isNot(contains('${option.inSeconds} ')));
        }
      }
    });

    test('the detector is constructed with the configured threshold', () {
      // The slider writes a duration; the detector is what consumes it.
      for (final option in [
        const Duration(seconds: 30),
        const Duration(minutes: 2),
        const Duration(hours: 1),
      ]) {
        final detector = StopDetector(tripId: 1, minimumStopDuration: option);
        expect(detector.minimumStopDuration, option);
      }

      expect(
        StopDetector(tripId: 1).minimumStopDuration,
        const Duration(minutes: 2),
      );
    });
  });
}
