import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/metric_definition.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/trip_analysis.dart';
import 'package:car_tracker/screens/trip_details/widgets/detail_section.dart';
import 'package:car_tracker/screens/trip_details/widgets/metric_info.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_detail_hero.dart';
import 'package:car_tracker/screens/trip_history/widgets/trip_summary_card.dart';
import 'package:car_tracker/services/trip/stop_detector.dart';
import 'package:car_tracker/services/trip/trip_analyzer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime baseTime = DateTime.utc(2026, 1, 1, 8, 0, 0);

LocationPoint point({
  required int secondsOffset,
  double latMilliDegrees = 0,
  double speed = 0,
  double altitude = 0,
}) {
  return LocationPoint(
    latitude: latMilliDegrees * 0.001,
    longitude: 0,
    altitude: altitude,
    speed: speed,
    bearing: 0,
    accuracy: 5,
    verticalAccuracy: 4,
    timestamp: baseTime.add(Duration(seconds: secondsOffset)),
  );
}

Trip trip() {
  return Trip(
    name: 'Test Trip',
    vehicleId: 1,
    startTime: baseTime,
    endTime: baseTime.add(const Duration(minutes: 10)),
    createdAt: baseTime,
    startLatitude: 0,
    startLongitude: 0,
    totalDistance: 5000,
    movingDuration: 400,
    maxSpeed: 25,
  );
}

/// A short route with movement, a stop, and some climb, so every section of
/// the hero has a real number behind it.
TripAnalysis analysis() {
  return const TripAnalyzer().analyze(
    trip: trip(),
    route: [
      for (var i = 0; i < 20; i++)
        point(
          secondsOffset: i * 10,
          latMilliDegrees: i.toDouble(),
          speed: i < 15 ? 11.0 : 0.0,
          altitude: 100.0 + i * 2,
        ),
    ],
  );
}

Future<void> pump(WidgetTester tester, Widget child, {double scale = 1.0}) {
  return tester.pumpWidget(
    MaterialApp(
      builder: (context, built) => MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: built!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: child,
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('registry coverage', () {
    test('every metric id has a definition', () {
      for (final id in MetricId.values) {
        expect(
          () => MetricDefinitions.of(id),
          returnsNormally,
          reason: '$id has no definition',
        );
      }
      expect(MetricDefinitions.all.length, MetricId.values.length);
    });

    test('every definition is populated and self-consistent', () {
      MetricDefinitions.all.forEach((id, definition) {
        expect(definition.id, id, reason: '$id is filed under the wrong key');
        expect(definition.title.trim(), isNotEmpty);
        // Long enough that it cannot be a bare restatement of the label.
        expect(
          definition.description.length,
          greaterThan(40),
          reason: '${definition.title} has a stub description',
        );
        expect(definition.description.trim(), endsWith('.'));
        expect(definition.unit?.trim(), isNot(''));
        expect(definition.caveat?.trim(), isNot(''));
      });
    });

    test('the metrics the Trips experience surfaces are all defined', () {
      // Named explicitly so removing a definition that a screen relies on
      // fails here rather than at runtime.
      const required = <MetricId>[
        MetricId.totalDuration,
        MetricId.movingDuration,
        MetricId.stoppedDuration,
        MetricId.totalDistance,
        MetricId.averageSpeed,
        MetricId.averageMovingSpeed,
        MetricId.maxSpeed,
        MetricId.medianSpeed,
        MetricId.percentile85Speed,
        MetricId.pointCount,
        MetricId.historyTripCount,
        MetricId.historyTotalDistance,
        MetricId.historyDrivingTime,
        MetricId.historyMaxSpeed,
        MetricId.startElevation,
        MetricId.endElevation,
        MetricId.minElevation,
        MetricId.maxElevation,
        MetricId.netElevation,
        MetricId.ascent,
        MetricId.descent,
        MetricId.maxUphillGradient,
        MetricId.maxDownhillGradient,
        MetricId.averageUphillGradient,
        MetricId.averageDownhillGradient,
        MetricId.stopCount,
        MetricId.totalStopped,
        MetricId.longestStop,
        MetricId.averageStop,
        MetricId.stopDuration,
        MetricId.stopAccuracy,
        MetricId.observedFixes,
        MetricId.usableFixShare,
        MetricId.averageAccuracy,
        MetricId.bestAccuracy,
        MetricId.worstAccuracy,
        MetricId.verticalAccuracy,
        MetricId.rejectedPoints,
        MetricId.lifetimeDistance,
        MetricId.lifetimeTripCount,
        MetricId.lifetimeDrivingTime,
        MetricId.averageTripDistance,
        MetricId.longestTrip,
        MetricId.lifetimeAverageSpeed,
        MetricId.vehicleTopSpeed,
        MetricId.vehicleHighestElevation,
        MetricId.configuredEconomy,
        MetricId.configuredFuelPrice,
        MetricId.tankCapacity,
        MetricId.estimatedFuelConsumed,
        MetricId.estimatedFuelCost,
        MetricId.odometerReading,
      ];

      for (final id in required) {
        expect(MetricDefinitions.all.containsKey(id), isTrue, reason: '$id');
      }
    });
  });

  group('no inconsistent duplication', () {
    test('no two metrics share a title', () {
      final byTitle = <String, List<MetricId>>{};
      MetricDefinitions.all.forEach((id, definition) {
        byTitle.putIfAbsent(definition.title, () => []).add(id);
      });

      final clashes = byTitle.entries.where((e) => e.value.length > 1);
      expect(
        clashes,
        isEmpty,
        reason: 'Same title, different definitions: '
            '${clashes.map((e) => '${e.key} -> ${e.value}').join(', ')}',
      );
    });

    test('no two metrics share a description', () {
      // Two ids describing the same thing means one of them should have been
      // reused instead, which is how definitions drift apart.
      final seen = <String, MetricId>{};
      MetricDefinitions.all.forEach((id, definition) {
        final previous = seen[definition.description];
        expect(
          previous,
          isNull,
          reason: '$id repeats the description of $previous',
        );
        seen[definition.description] = id;
      });
    });

    test('a metric reads the same wherever it is shown', () {
      // Same id in two places resolves to the identical definition object,
      // which is what stops the two copies from diverging.
      expect(
        identical(
          MetricDefinitions.of(MetricId.estimatedFuelConsumed),
          MetricDefinitions.of(MetricId.estimatedFuelConsumed),
        ),
        isTrue,
      );
      expect(
        MetricDefinitions.of(MetricId.pointCount).description,
        MetricDefinitions.of(MetricId.pointCount).description,
      );
    });
  });

  group('definitions match the implementation', () {
    test('duration definitions describe what TripAnalyzer computes', () {
      final total = MetricDefinitions.of(MetricId.totalDuration);
      final moving = MetricDefinitions.of(MetricId.movingDuration);
      final stopped = MetricDefinitions.of(MetricId.stoppedDuration);

      // Total is press-start -> press-stop wall clock, and explicitly not
      // derived from the GPS points.
      expect(total.description, contains('start'));
      expect(total.description, contains('stop'));
      expect(total.caveat, contains('Not derived from the GPS points'));
      expect(total.caveat!.toLowerCase(), contains('never shortens it'));
      expect(total.caveat, contains('stored points'));

      // Moving uses the averaged-endpoint threshold.
      expect(
        moving.description,
        contains('${TripAnalyzer.movingSpeedThreshold} m/s'),
        reason: 'the moving threshold in the text must be the real constant',
      );
      expect(moving.description.toLowerCase(), contains('average'));
      expect(moving.caveat, isNotNull);

      // Stopped is total minus moving, clamped, and absorbs both paused time
      // and anything the GPS could not classify, so the two add up.
      expect(stopped.description, contains('Total duration minus moving'));
      expect(stopped.description.toLowerCase(), contains('paused'));
      expect(stopped.description.toLowerCase(), contains('traffic'));
      expect(stopped.caveat!.toLowerCase(), contains('negative'));
      expect(stopped.caveat, contains('add up to\nthe total'.replaceAll('\n', ' ')));

      // All three are derived, never read from a sensor.
      for (final definition in [total, moving, stopped]) {
        expect(definition.source, MetricSource.calculated);
        expect(definition.unit, 'hh:mm:ss');
      }

      // Pause is not a fourth user-facing duration.
      expect(
        MetricDefinitions.all.keys.where(
          (id) => id.name.toLowerCase().contains('pause'),
        ),
        isEmpty,
      );
    });

    test('the duration definitions match what the analyzer returns', () {
      // A 60 minute session with a 10 minute pause and GPS covering only the
      // middle of it: exactly the case the definitions describe.
      final start = DateTime.utc(2026, 8, 14, 10);
      final analysis = const TripAnalyzer().analyze(
        trip: Trip(
          name: 'Definition check',
          vehicleId: 1,
          startTime: start,
          endTime: start.add(const Duration(minutes: 60)),
          createdAt: start,
          startLatitude: 0,
          startLongitude: 0,
          pausedDuration: 600,
        ),
        route: [
          for (var i = 0; i < 10; i++)
            point(
              secondsOffset: 600 + i * 60,
              latMilliDegrees: i.toDouble(),
              speed: 11,
            ),
        ],
      );

      // "the whole trip, from pressing start to pressing stop"
      expect(analysis.totalDuration, const Duration(minutes: 60));
      // "moving and stopped always add up to the total", pause included
      expect(
        analysis.movingDuration + analysis.stoppedDuration,
        analysis.totalDuration,
      );
      // The 10 paused minutes are inside stopped, not a metric of their own.
      expect(
        analysis.stoppedDuration,
        greaterThanOrEqualTo(const Duration(minutes: 10)),
      );
      // "a slow first fix ... never shortens it": the points span 9 minutes.
      expect(
        analysis.samples.last.timestamp.difference(
          analysis.samples.first.timestamp,
        ),
        const Duration(minutes: 9),
      );
    });

    test('stop definitions point at the configurable threshold', () {
      final stopCount = MetricDefinitions.of(MetricId.stopCount);

      // The threshold is a setting now, so the text must send the reader to
      // Settings rather than quoting a number that may not be theirs.
      expect(stopCount.description, contains('Settings'));
      expect(stopCount.description, contains('threshold'));
      expect(stopCount.caveat, contains('traffic lights'));
      expect(stopCount.caveat, contains('stopped duration'));

      // Stops are a subset of stopped time, and the definition says so.
      expect(
        MetricDefinitions.of(MetricId.totalStopped).caveat,
        contains('stopped duration'),
      );
    });

    test('stop detection thresholds are configurable within real bounds', () {
      expect(
        StopDetector.defaultMinimumStopDuration,
        const Duration(minutes: 2),
      );
      expect(StopDetector.minimumConfigurable, const Duration(seconds: 30));
      expect(StopDetector.maximumConfigurable, const Duration(hours: 1));
    });

    test('climb definitions quote the real smoothing and noise floor', () {
      final ascent = MetricDefinitions.of(MetricId.ascent);
      expect(
        ascent.description,
        contains('${TripAnalyzer.elevationSmoothingWindow}-point'),
      );
      expect(
        ascent.description,
        contains('${TripAnalyzer.elevationNoiseThreshold.toInt()} m'),
      );
      expect(
        MetricDefinitions.of(MetricId.maxUphillGradient).description,
        contains('${TripAnalyzer.minGradientDistance.toInt()} m'),
      );
      expect(
        MetricDefinitions.of(MetricId.maxUphillGradient).caveat,
        contains('${TripAnalyzer.maxPlausibleGradient.toInt()}%'),
      );
    });

    test('estimates are labelled as estimates, settings as recorded', () {
      expect(
        MetricDefinitions.of(MetricId.estimatedFuelConsumed).source,
        MetricSource.estimated,
      );
      expect(
        MetricDefinitions.of(MetricId.estimatedFuelCost).source,
        MetricSource.estimated,
      );
      expect(
        MetricDefinitions.of(MetricId.configuredEconomy).source,
        MetricSource.recorded,
      );
      // The consumption estimate must say what it multiplies, not imply a
      // measurement the app never takes.
      expect(
        MetricDefinitions.of(MetricId.estimatedFuelConsumed).description,
        contains('100'),
      );
      expect(
        MetricDefinitions.of(MetricId.estimatedFuelConsumed).caveat,
        contains('logged fill-ups'),
      );
    });

    test('gps retention is only claimed where it was measured', () {
      final rejected = MetricDefinitions.of(MetricId.rejectedPoints);
      expect(rejected.description, contains('not written'));
      expect(rejected.caveat, contains('cannot be reported'));

      // Newer trips can answer it, and the definitions say what from.
      expect(
        MetricDefinitions.of(MetricId.observedFixes).description,
        contains('including'),
      );
      expect(
        MetricDefinitions.of(MetricId.observedFixes).caveat,
        contains('Older trips'),
      );
      expect(
        MetricDefinitions.of(MetricId.usableFixShare).description,
        contains('not lost'),
      );
    });
  });

  group('accessibility labels', () {
    test('every metric has an "About …" label', () {
      for (final id in MetricId.values) {
        final label = MetricDefinitions.semanticLabel(id);
        expect(label, startsWith('About '));
        expect(label, contains(MetricDefinitions.of(id).title));
      }
    });

    test('the label reads as expected for average moving speed', () {
      expect(
        MetricDefinitions.semanticLabel(MetricId.averageMovingSpeed),
        'About Average moving speed',
      );
    });
  });

  group('MetricInfoButton', () {
    testWidgets('renders with its accessibility label and a 44pt target', (
      tester,
    ) async {
      await pump(
        tester,
        const DetailMetricRow(
          label: 'Moving duration',
          value: '00:06:40',
          metric: MetricId.movingDuration,
        ),
      );

      expect(
        find.bySemanticsLabel('About Moving duration'),
        findsOneWidget,
      );

      final size = tester.getSize(find.byType(MetricInfoButton));
      expect(size.height, greaterThanOrEqualTo(44));
    });

    testWidgets('opens the matching definition without navigating away', (
      tester,
    ) async {
      await pump(
        tester,
        const DetailMetricRow(
          label: 'Moving duration',
          value: '00:06:40',
          metric: MetricId.movingDuration,
        ),
      );

      await tester.tap(find.byType(MetricInfoButton));
      await tester.pumpAndSettle();

      final definition = MetricDefinitions.of(MetricId.movingDuration);
      // Scoped to the sheet: the row underneath carries the same label.
      expect(
        find.descendant(
          of: find.byType(TranslucentSurface),
          matching: find.text(definition.title),
        ),
        findsOneWidget,
      );
      expect(find.text(definition.description), findsOneWidget);
      expect(find.text(definition.caveat!), findsOneWidget);
      // The row underneath is still mounted: this is a sheet, not a push.
      expect(find.text('Moving duration'), findsWidgets);

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text(definition.description), findsNothing);
    });

    testWidgets('shows the provenance tag for a calculated metric', (
      tester,
    ) async {
      await pump(
        tester,
        const DetailMetricRow(
          label: 'Stopped duration',
          value: '00:03:20',
          metric: MetricId.stoppedDuration,
        ),
      );

      await tester.tap(find.byType(MetricInfoButton));
      await tester.pumpAndSettle();

      expect(find.text('CALC'), findsOneWidget);
      expect(find.text('Measured in hh:mm:ss'), findsOneWidget);
    });

    testWidgets('a row without a metric has no info control', (tester) async {
      await pump(
        tester,
        const DetailMetricRow(label: 'Date', value: '1 January 2026'),
      );

      expect(find.byType(MetricInfoButton), findsNothing);
    });
  });

  group('presentation on the Trips surfaces', () {
    testWidgets('the trip hero exposes every headline metric', (tester) async {
      await pump(tester, TripDetailHero(analysis: analysis()));

      for (final id in [
        MetricId.totalDistance,
        MetricId.totalDuration,
        MetricId.movingDuration,
        MetricId.stoppedDuration,
        MetricId.averageSpeed,
        MetricId.averageMovingSpeed,
        MetricId.maxSpeed,
      ]) {
        expect(
          find.bySemanticsLabel(
            RegExp(RegExp.escape(MetricDefinitions.semanticLabel(id))),
          ),
          findsOneWidget,
          reason: 'no info affordance for $id',
        );
      }
    });

    testWidgets('tapping a hero stat opens that stat\'s definition', (
      tester,
    ) async {
      await pump(tester, TripDetailHero(analysis: analysis()));

      await tester.tap(
        find.bySemanticsLabel(
          RegExp(
            RegExp.escape(
              MetricDefinitions.semanticLabel(MetricId.averageMovingSpeed),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final definition = MetricDefinitions.of(MetricId.averageMovingSpeed);
      expect(find.text(definition.description), findsOneWidget);
    });

    testWidgets('the history summary defines its in-view aggregates', (
      tester,
    ) async {
      await pump(tester, TripSummaryCard(trips: [trip(), trip()]));

      for (final id in [
        MetricId.historyTripCount,
        MetricId.historyTotalDistance,
        MetricId.historyDrivingTime,
        MetricId.historyMaxSpeed,
      ]) {
        expect(
          find.bySemanticsLabel(
            RegExp(RegExp.escape(MetricDefinitions.semanticLabel(id))),
          ),
          findsOneWidget,
          reason: 'no info affordance for $id',
        );
      }

      await tester.tap(
        find.bySemanticsLabel(
          RegExp(
            RegExp.escape(
              MetricDefinitions.semanticLabel(MetricId.historyDrivingTime),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(MetricDefinitions.of(MetricId.historyDrivingTime).description),
        findsOneWidget,
      );
    });
  });

  group('large text', () {
    for (final scale in [1.3, 2.0]) {
      testWidgets('metric rows do not overflow at ${scale}x', (tester) async {
        await pump(
          tester,
          Column(
            children: [
              for (final id in [
                MetricId.movingDuration,
                MetricId.percentile85Speed,
                MetricId.averageUphillGradient,
              ])
                DetailMetricRow(
                  label: MetricDefinitions.of(id).title,
                  value: '00:00:00',
                  unit: MetricDefinitions.of(id).unit,
                  metric: id,
                  source: MetricSource.calculated,
                ),
            ],
          ),
          scale: scale,
        );

        expect(tester.takeException(), isNull);
      });

      testWidgets('the trip hero does not overflow at ${scale}x', (
        tester,
      ) async {
        await pump(tester, TripDetailHero(analysis: analysis()), scale: scale);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the history summary does not overflow at ${scale}x', (
        tester,
      ) async {
        await pump(tester, TripSummaryCard(trips: [trip()]), scale: scale);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the definition sheet does not overflow at ${scale}x', (
        tester,
      ) async {
        await pump(
          tester,
          const DetailMetricRow(
            label: 'Max uphill grade',
            value: '8.4',
            unit: '%',
            metric: MetricId.maxUphillGradient,
          ),
          scale: scale,
        );

        await tester.tap(find.byType(MetricInfoButton));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      });
    }
  });
}
