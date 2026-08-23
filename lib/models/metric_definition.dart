import 'package:car_tracker/models/trip_analysis.dart';

/// Every metric that carries an explanation.
///
/// One id per underlying value, so a metric shown in more than one place
/// cannot end up with two different explanations.
enum MetricId {
  // Durations
  totalDuration,
  movingDuration,
  stoppedDuration,

  // Distance and speed
  totalDistance,
  averageSpeed,
  averageMovingSpeed,
  maxSpeed,
  medianSpeed,
  percentile85Speed,

  // Points
  pointCount,

  // Trip History aggregates
  historyTripCount,
  historyTotalDistance,
  historyTotalDuration,
  historyDrivingTime,
  historyAverageSpeed,
  historyMaxSpeed,

  // Elevation
  startElevation,
  endElevation,
  minElevation,
  maxElevation,
  netElevation,
  ascent,
  descent,

  // Gradient
  maxUphillGradient,
  maxDownhillGradient,
  averageUphillGradient,
  averageDownhillGradient,

  // Stops
  stopCount,
  totalStopped,
  longestStop,
  averageStop,
  stopDuration,
  stopAccuracy,

  // GPS quality
  observedFixes,
  usableFixShare,
  averageAccuracy,
  bestAccuracy,
  worstAccuracy,
  verticalAccuracy,
  rejectedPoints,

  // Vehicle lifetime
  lifetimeDistance,
  lifetimeTripCount,
  lifetimeDrivingTime,
  averageTripDistance,
  longestTrip,
  lifetimeAverageSpeed,
  vehicleTopSpeed,
  vehicleHighestElevation,

  // Fuel
  configuredEconomy,
  configuredFuelPrice,
  tankCapacity,
  estimatedFuelConsumed,
  estimatedFuelCost,
  odometerReading,

  // Navigation
  plannedDistance,
  plannedDuration,
  rerouteCount,
}

/// What a metric means, how this app computes it, and where the number comes
/// from.
class MetricDefinition {
  const MetricDefinition({
    required this.id,
    required this.title,
    required this.description,
    required this.source,
    this.unit,
    this.caveat,
  });

  final MetricId id;

  /// Human name, matching the label shown beside the value.
  final String title;

  /// What it represents and how it is actually calculated here.
  final String description;

  /// Whether the number is recorded, derived, or inferred from settings.
  final MetricSource source;

  /// Display unit, when the metric has one.
  final String? unit;

  /// Exclusions, thresholds, or accuracy limits worth knowing.
  final String? caveat;
}

/// The single registry of metric explanations.
///
/// Descriptions state what the code actually does, including the thresholds in
/// [TripAnalyzer], rather than generic definitions. When a calculation changes,
/// this file is the one place the wording has to change with it.
abstract final class MetricDefinitions {
  /// Movement threshold used throughout, in m/s. Mirrors
  /// `TripAnalyzer.movingSpeedThreshold`.
  static const String _movingThreshold = '0.5 m/s';

  static const Map<MetricId, MetricDefinition> _all = {
    // ── Durations ────────────────────────────────────────────────
    MetricId.totalDuration: MetricDefinition(
      id: MetricId.totalDuration,
      title: 'Total duration',
      unit: 'hh:mm:ss',
      source: MetricSource.calculated,
      description:
          'The whole trip, from pressing start to pressing stop. Naming the '
          'trip afterwards is not part of it.',
      caveat:
          'Not derived from the GPS points, so a slow first fix, a signal '
          'dropout, or sitting still at the end never shortens it. If a trip '
          'has no recorded end time, this falls back to the span of its '
          'stored points.',
    ),
    MetricId.movingDuration: MetricDefinition(
      id: MetricId.movingDuration,
      title: 'Moving duration',
      unit: 'hh:mm:ss',
      source: MetricSource.calculated,
      description:
          'The part of the trip spent moving. Each gap between two consecutive '
          'stored points counts as moving when the average of their two '
          'reported speeds exceeds $_movingThreshold.',
      caveat:
          'Because the two endpoint speeds are averaged, a segment where you '
          'slow to a stop still counts as moving.',
    ),
    MetricId.stoppedDuration: MetricDefinition(
      id: MetricId.stoppedDuration,
      title: 'Stopped duration',
      unit: 'hh:mm:ss',
      source: MetricSource.calculated,
      description:
          'Total duration minus moving duration: every part of the trip the '
          'vehicle was not moving. Traffic lights, jams, waiting, parking, and '
          'any stretch you paused tracking all count here.',
      caveat:
          'Time the GPS could not speak for lands here too — before the first '
          'fix or during a dropout — so moving and stopped always add up to '
          'the total. Never negative.',
    ),

    // ── Distance and speed ───────────────────────────────────────
    MetricId.totalDistance: MetricDefinition(
      id: MetricId.totalDistance,
      title: 'Total distance',
      unit: 'km',
      source: MetricSource.calculated,
      description:
          'Sum of the great-circle distance between each pair of consecutive '
          'stored GPS points.',
      caveat:
          'Measured from GPS, not the vehicle odometer, and recomputed from '
          'the route rather than read from the saved total.',
    ),
    MetricId.averageSpeed: MetricDefinition(
      id: MetricId.averageSpeed,
      title: 'Average speed',
      unit: 'km/h',
      source: MetricSource.calculated,
      description:
          'Total distance divided by the recording duration, so time spent '
          'stopped pulls this number down, and time paused does not.',
    ),
    MetricId.averageMovingSpeed: MetricDefinition(
      id: MetricId.averageMovingSpeed,
      title: 'Average moving speed',
      unit: 'km/h',
      source: MetricSource.calculated,
      description:
          'Total distance divided by the moving duration only, so time spent '
          'stopped is excluded. Always at least as high as average speed.',
    ),
    MetricId.maxSpeed: MetricDefinition(
      id: MetricId.maxSpeed,
      title: 'Max speed',
      unit: 'km/h',
      source: MetricSource.recorded,
      description:
          'The highest instantaneous speed reported by GPS at any single '
          'stored point.',
      caveat:
          'Taken straight from the device\'s speed reading, not derived from '
          'distance over time, so a bad fix can inflate it.',
    ),
    MetricId.medianSpeed: MetricDefinition(
      id: MetricId.medianSpeed,
      title: 'Median speed',
      unit: 'km/h',
      source: MetricSource.calculated,
      description:
          'The middle value once every stored point\'s speed is sorted. Half '
          'the points were slower, half faster.',
      caveat:
          'Counts points, not time, and includes stationary points, so a trip '
          'with long stops has a low median.',
    ),
    MetricId.percentile85Speed: MetricDefinition(
      id: MetricId.percentile85Speed,
      title: '85th percentile speed',
      unit: 'km/h',
      source: MetricSource.calculated,
      description:
          'The speed that 85% of stored points were at or below, interpolated '
          'between the two neighbouring points. A cruising speed that ignores '
          'brief peaks.',
    ),
    MetricId.pointCount: MetricDefinition(
      id: MetricId.pointCount,
      title: 'Recorded points',
      source: MetricSource.recorded,
      description:
          'How many GPS fixes are stored for this trip. Every one of them '
          'passed the recording filter, and any with invalid coordinates were '
          'discarded before analysis.',
    ),

    // ── Trip History aggregates ──────────────────────────────────
    MetricId.historyTripCount: MetricDefinition(
      id: MetricId.historyTripCount,
      title: 'Trips in view',
      source: MetricSource.calculated,
      description:
          'How many trips match the filters and search currently applied, '
          'which is exactly the list shown below. It is not a lifetime total.',
    ),
    MetricId.historyTotalDistance: MetricDefinition(
      id: MetricId.historyTotalDistance,
      title: 'Distance in view',
      unit: 'km',
      source: MetricSource.calculated,
      description:
          'The saved distance of every trip currently in view, added together.',
      caveat:
          'Uses each trip\'s stored distance rather than re-measuring its '
          'route, and a trip with no saved distance counts as zero.',
    ),
    MetricId.historyTotalDuration: MetricDefinition(
      id: MetricId.historyTotalDuration,
      title: 'Total time in view',
      source: MetricSource.calculated,
      description:
          'The total duration of every trip currently in view, added '
          'together: all the time from starting each trip to stopping it, '
          'moving or not.',
      caveat:
          'A trip saved without a duration contributes nothing to this total.',
    ),
    MetricId.historyDrivingTime: MetricDefinition(
      id: MetricId.historyDrivingTime,
      title: 'Moving time in view',
      source: MetricSource.calculated,
      description:
          'The moving duration of every trip currently in view, added '
          'together, so time stopped mid-trip is excluded.',
      caveat:
          'A trip saved without a moving duration contributes nothing to this '
          'total.',
    ),
    MetricId.historyAverageSpeed: MetricDefinition(
      id: MetricId.historyAverageSpeed,
      title: 'Average speed in view',
      unit: 'km/h',
      source: MetricSource.calculated,
      description:
          'Combined distance divided by combined total time across the trips '
          'in view, so time spent stopped pulls it down — the same basis as a '
          'single trip\'s average speed.',
      caveat:
          'Trips saved without a duration are left out of both halves rather '
          'than counted as instantaneous.',
    ),
    MetricId.historyMaxSpeed: MetricDefinition(
      id: MetricId.historyMaxSpeed,
      title: 'Max speed in view',
      unit: 'km/h',
      source: MetricSource.recorded,
      description:
          'The highest speed reached on any single trip currently in view.',
      caveat:
          'Like any single trip\'s max speed, this is the device\'s reported '
          'speed at one point, so a bad fix can inflate it.',
    ),

    // ── Elevation ────────────────────────────────────────────────
    MetricId.startElevation: MetricDefinition(
      id: MetricId.startElevation,
      title: 'Start elevation',
      unit: 'm',
      source: MetricSource.recorded,
      description: 'Raw GPS altitude at the first stored point.',
    ),
    MetricId.endElevation: MetricDefinition(
      id: MetricId.endElevation,
      title: 'End elevation',
      unit: 'm',
      source: MetricSource.recorded,
      description: 'Raw GPS altitude at the last stored point.',
    ),
    MetricId.minElevation: MetricDefinition(
      id: MetricId.minElevation,
      title: 'Minimum elevation',
      unit: 'm',
      source: MetricSource.recorded,
      description: 'Lowest raw GPS altitude across all stored points.',
    ),
    MetricId.maxElevation: MetricDefinition(
      id: MetricId.maxElevation,
      title: 'Maximum elevation',
      unit: 'm',
      source: MetricSource.recorded,
      description: 'Highest raw GPS altitude across all stored points.',
    ),
    MetricId.netElevation: MetricDefinition(
      id: MetricId.netElevation,
      title: 'Net elevation change',
      unit: 'm',
      source: MetricSource.calculated,
      description:
          'End elevation minus start elevation. Positive means the trip '
          'finished higher than it began.',
      caveat:
          'Says nothing about the climbing in between; use ascent and descent '
          'for that.',
    ),
    MetricId.ascent: MetricDefinition(
      id: MetricId.ascent,
      title: 'Total ascent',
      unit: 'm',
      source: MetricSource.calculated,
      description:
          'Cumulative climb. Altitude is first smoothed with a 5-point moving '
          'average, then a rise only counts once it exceeds 3 m from the last '
          'counted point.',
      caveat:
          'The 3 m threshold exists because GPS altitude drifts by several '
          'metres at rest; without it a parked car would appear to climb.',
    ),
    MetricId.descent: MetricDefinition(
      id: MetricId.descent,
      title: 'Total descent',
      unit: 'm',
      source: MetricSource.calculated,
      description:
          'Cumulative drop, measured the same way as ascent: smoothed '
          'altitude, and only counted once a fall exceeds 3 m.',
    ),

    // ── Gradient ─────────────────────────────────────────────────
    MetricId.maxUphillGradient: MetricDefinition(
      id: MetricId.maxUphillGradient,
      title: 'Max uphill grade',
      unit: '%',
      source: MetricSource.calculated,
      description:
          'Steepest climb found, measured as rise over run across segments of '
          'at least 20 m of horizontal travel using smoothed altitude.',
      caveat:
          'Grades beyond 30% are treated as GPS artefacts and discarded, so a '
          'single noisy fix cannot register as a cliff.',
    ),
    MetricId.maxDownhillGradient: MetricDefinition(
      id: MetricId.maxDownhillGradient,
      title: 'Max downhill grade',
      unit: '%',
      source: MetricSource.calculated,
      description:
          'Steepest descent found, measured the same way as the uphill grade. '
          'Shown as a negative percentage.',
    ),
    MetricId.averageUphillGradient: MetricDefinition(
      id: MetricId.averageUphillGradient,
      title: 'Average uphill grade',
      unit: '%',
      source: MetricSource.calculated,
      description:
          'Mean of every measured segment whose grade was positive. Flat and '
          'downhill segments are excluded.',
    ),
    MetricId.averageDownhillGradient: MetricDefinition(
      id: MetricId.averageDownhillGradient,
      title: 'Average downhill grade',
      unit: '%',
      source: MetricSource.calculated,
      description:
          'Mean of every measured segment whose grade was negative. Flat and '
          'uphill segments are excluded.',
    ),

    // ── Stops ────────────────────────────────────────────────────
    MetricId.stopCount: MetricDefinition(
      id: MetricId.stopCount,
      title: 'Stops',
      source: MetricSource.recorded,
      description:
          'Places the vehicle stood still for longer than the threshold set in '
          'Settings. While recording, a stationary period is watched but not '
          'saved until it outlasts that threshold, and any real movement '
          'cancels it.',
      caveat:
          'Short waits such as traffic lights are ignored on purpose. They '
          'still count toward stopped duration. Fixes too inaccurate to trust '
          'neither start a stop nor end one.',
    ),
    MetricId.totalStopped: MetricDefinition(
      id: MetricId.totalStopped,
      title: 'Time stopped at stops',
      unit: 'hh:mm:ss',
      source: MetricSource.calculated,
      description:
          'Combined length of the stops listed here.',
      caveat:
          'Smaller than the trip\'s stopped duration, which also counts every '
          'short wait that never became a stop.',
    ),
    MetricId.longestStop: MetricDefinition(
      id: MetricId.longestStop,
      title: 'Longest stop',
      unit: 'hh:mm:ss',
      source: MetricSource.calculated,
      description: 'Duration of the single longest recorded stop.',
    ),
    MetricId.averageStop: MetricDefinition(
      id: MetricId.averageStop,
      title: 'Average stop',
      unit: 'hh:mm:ss',
      source: MetricSource.calculated,
      description:
          'Combined stop time divided by the number of stops.',
    ),
    MetricId.stopDuration: MetricDefinition(
      id: MetricId.stopDuration,
      title: 'Stop duration',
      unit: 'hh:mm:ss',
      source: MetricSource.recorded,
      description:
          'How long this one stop lasted: from the fix where the vehicle went '
          'still to the fix where it moved again.',
      caveat:
          'The clock starts when the vehicle stopped, not when the stop '
          'threshold was crossed, so a stop is never reported as shorter than '
          'it was.',
    ),
    MetricId.stopAccuracy: MetricDefinition(
      id: MetricId.stopAccuracy,
      title: 'Stop accuracy',
      unit: 'm',
      source: MetricSource.recorded,
      description:
          'Uncertainty of the coordinates shown for this stop. The position is '
          'taken from the most accurate fix observed while stopped, and this '
          'is that fix\'s accuracy radius.',
    ),

    // ── GPS quality ──────────────────────────────────────────────
    MetricId.observedFixes: MetricDefinition(
      id: MetricId.observedFixes,
      title: 'Fixes observed',
      source: MetricSource.recorded,
      description:
          'Every position the recorder was handed during the trip, including '
          'the ones the filter kept out of the route because the vehicle had '
          'barely moved.',
      caveat:
          'Only counted for trips recorded since the app started keeping this '
          'figure. Older trips show a dash rather than a guess.',
    ),
    MetricId.usableFixShare: MetricDefinition(
      id: MetricId.usableFixShare,
      title: 'Kept for the route',
      unit: '%',
      source: MetricSource.calculated,
      description:
          'Share of observed fixes that became route points. The rest were '
          'skipped for being too close to the previous point, too inaccurate, '
          'or out of order — not lost: they still fed stop detection and these '
          'quality figures.',
      caveat:
          'A low share on a trip with long waits is normal, because a parked '
          'car produces fixes that add nothing to the route.',
    ),
    MetricId.averageAccuracy: MetricDefinition(
      id: MetricId.averageAccuracy,
      title: 'Average accuracy',
      unit: 'm',
      source: MetricSource.calculated,
      description:
          'Mean horizontal accuracy radius reported by the device across all '
          'stored points. Lower is better.',
    ),
    MetricId.bestAccuracy: MetricDefinition(
      id: MetricId.bestAccuracy,
      title: 'Best accuracy',
      unit: 'm',
      source: MetricSource.calculated,
      description:
          'Smallest horizontal accuracy radius recorded, i.e. the most precise '
          'fix of the trip.',
    ),
    MetricId.worstAccuracy: MetricDefinition(
      id: MetricId.worstAccuracy,
      title: 'Worst accuracy',
      unit: 'm',
      source: MetricSource.calculated,
      description:
          'Largest horizontal accuracy radius recorded, i.e. the least precise '
          'fix that was still accepted.',
    ),
    MetricId.verticalAccuracy: MetricDefinition(
      id: MetricId.verticalAccuracy,
      title: 'Vertical accuracy',
      unit: 'm',
      source: MetricSource.calculated,
      description:
          'Mean vertical accuracy across the stored points that reported one. '
          'It bounds how much to trust the elevation figures.',
      caveat: 'Not every device reports vertical accuracy.',
    ),
    MetricId.rejectedPoints: MetricDefinition(
      id: MetricId.rejectedPoints,
      title: 'Rejected points',
      source: MetricSource.recorded,
      description:
          'Recording saves only the fixes that joined the route, so fixes '
          'skipped for being too close together, too inaccurate, or out of '
          'order are not written to the database.',
      caveat:
          'This trip predates the observation counter, so its retention '
          'cannot be reported. Trips recorded since show both figures.',
    ),

    // ── Navigation ───────────────────────────────────────────────
    MetricId.plannedDistance: MetricDefinition(
      id: MetricId.plannedDistance,
      title: 'Planned distance',
      unit: 'km',
      source: MetricSource.recorded,
      description:
          'How far the routing service said this journey would be, measured '
          'when the route was first calculated. It is the plan, not the '
          'drive: the actual distance beside it comes from GPS and is what '
          'the vehicle really covered.',
      caveat:
          'A route replaced mid-journey does not change this figure — it is '
          'kept as it was so the original estimate can be compared with what '
          'happened.',
    ),
    MetricId.plannedDuration: MetricDefinition(
      id: MetricId.plannedDuration,
      title: 'Planned duration',
      unit: 'hh:mm:ss',
      source: MetricSource.recorded,
      description:
          'How long the routing service estimated this journey would take, '
          'from the first route it produced. Routing estimates assume typical '
          'conditions and know nothing about the traffic on the day.',
      caveat:
          'Not comparable with the actual duration when the drive included '
          'stops the route never planned for.',
    ),
    MetricId.rerouteCount: MetricDefinition(
      id: MetricId.rerouteCount,
      title: 'Reroutes',
      source: MetricSource.recorded,
      description:
          'How many times the route was recalculated because the vehicle had '
          'left the planned one. A reroute needs a sustained deviation across '
          'several fixes, so ordinary GPS noise never counts.',
      caveat:
          'A reroute that failed — no connection, or the service unavailable '
          '— is not counted here, because the route was not replaced.',
    ),

    // ── Vehicle lifetime ─────────────────────────────────────────
    MetricId.lifetimeDistance: MetricDefinition(
      id: MetricId.lifetimeDistance,
      title: 'Lifetime distance',
      unit: 'km',
      source: MetricSource.calculated,
      description:
          'Sum of the saved distance of every trip recorded with this vehicle.',
      caveat: 'GPS distance, which is independent of the odometer reading.',
    ),
    MetricId.lifetimeTripCount: MetricDefinition(
      id: MetricId.lifetimeTripCount,
      title: 'Lifetime trips',
      source: MetricSource.recorded,
      description: 'How many completed trips are recorded for this vehicle.',
    ),
    MetricId.lifetimeDrivingTime: MetricDefinition(
      id: MetricId.lifetimeDrivingTime,
      title: 'Driving time',
      unit: 'hh:mm:ss',
      source: MetricSource.calculated,
      description:
          'Sum of the moving duration of every trip for this vehicle, so time '
          'parked mid-trip is excluded.',
    ),
    MetricId.averageTripDistance: MetricDefinition(
      id: MetricId.averageTripDistance,
      title: 'Average trip',
      unit: 'km',
      source: MetricSource.calculated,
      description: 'Total distance divided by the number of trips.',
    ),
    MetricId.longestTrip: MetricDefinition(
      id: MetricId.longestTrip,
      title: 'Longest trip',
      unit: 'km',
      source: MetricSource.calculated,
      description:
          'Distance of the single longest trip recorded with this vehicle.',
    ),
    MetricId.lifetimeAverageSpeed: MetricDefinition(
      id: MetricId.lifetimeAverageSpeed,
      title: 'Lifetime average speed',
      unit: 'km/h',
      source: MetricSource.calculated,
      description:
          'Lifetime distance divided by lifetime driving time, so it is an '
          'average moving speed across every trip.',
    ),
    MetricId.vehicleTopSpeed: MetricDefinition(
      id: MetricId.vehicleTopSpeed,
      title: 'Top speed',
      unit: 'km/h',
      source: MetricSource.recorded,
      description:
          'Highest max speed recorded on any single trip with this vehicle.',
      caveat: 'Inherits the GPS speed caveat of a single trip\'s max speed.',
    ),
    MetricId.vehicleHighestElevation: MetricDefinition(
      id: MetricId.vehicleHighestElevation,
      title: 'Highest elevation',
      unit: 'm',
      source: MetricSource.recorded,
      description:
          'Highest elevation reached on any trip with this vehicle.',
    ),

    // ── Fuel ─────────────────────────────────────────────────────
    MetricId.configuredEconomy: MetricDefinition(
      id: MetricId.configuredEconomy,
      title: 'Configured economy',
      source: MetricSource.recorded,
      description:
          'The fuel economy you entered for this vehicle. It is a setting, not '
          'a measurement, and is stored as litres per 100 km whichever unit '
          'you enter it in.',
      caveat:
          'Nothing measures this yet. Logging full-tank fill-ups is what will '
          'allow real economy to be calculated later.',
    ),
    MetricId.configuredFuelPrice: MetricDefinition(
      id: MetricId.configuredFuelPrice,
      title: 'Fuel price',
      source: MetricSource.recorded,
      description:
          'The price per litre you entered for this vehicle, used only to turn '
          'an estimated litre figure into an estimated cost.',
    ),
    MetricId.tankCapacity: MetricDefinition(
      id: MetricId.tankCapacity,
      title: 'Tank capacity',
      unit: 'L',
      source: MetricSource.recorded,
      description: 'The tank size you entered for this vehicle.',
    ),
    MetricId.estimatedFuelConsumed: MetricDefinition(
      id: MetricId.estimatedFuelConsumed,
      title: 'Estimated fuel consumed',
      unit: 'L',
      source: MetricSource.estimated,
      description:
          'Distance multiplied by your configured economy: kilometres ÷ 100 × '
          'litres per 100 km. An estimate, not a measurement.',
      caveat:
          'Does not use your logged fill-ups, and is unavailable for electric '
          'vehicles or when no economy is configured.',
    ),
    MetricId.estimatedFuelCost: MetricDefinition(
      id: MetricId.estimatedFuelCost,
      title: 'Estimated fuel cost',
      source: MetricSource.estimated,
      description:
          'Estimated litres multiplied by your configured price per litre. An '
          'estimate built on another estimate.',
      caveat: 'Unavailable unless both economy and price are configured.',
    ),
    MetricId.odometerReading: MetricDefinition(
      id: MetricId.odometerReading,
      title: 'Odometer',
      unit: 'km',
      source: MetricSource.recorded,
      description:
          'The vehicle\'s latest odometer reading, from either a manual edit '
          'or a logged fill-up. It only ever moves forward.',
      caveat:
          'Kept separate from GPS trip distance; the two are never mixed.',
    ),
  };

  /// The definition for [id]. Every id in the enum has one.
  static MetricDefinition of(MetricId id) => _all[id]!;

  /// All definitions, for tests and audits.
  static Map<MetricId, MetricDefinition> get all => Map.unmodifiable(_all);

  /// Accessibility label for the info control beside a metric.
  static String semanticLabel(MetricId id) => 'About ${of(id).title}';
}
