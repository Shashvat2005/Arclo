import 'package:car_tracker/core/location/route_view.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/metric_definition.dart';
import 'package:car_tracker/models/recorded_stop.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/trip_analysis.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_legs_section.dart';
import 'package:car_tracker/screens/trip_details/widgets/post_filter_sheet.dart';
import 'package:car_tracker/screens/home/widgets/route_view_selector.dart';
import 'package:car_tracker/screens/trip_details/trip_map_screen.dart';
import 'package:car_tracker/screens/trip_details/widgets/detail_section.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_action_sheets.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_detail_format.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_export_sheet.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_detail_hero.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_line_chart.dart';
import 'package:car_tracker/screens/trip_details/widgets/stop_list.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_route_map.dart';
import 'package:car_tracker/core/navigation/coordinate_parser.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:car_tracker/services/trip/trip_analyzer.dart';
import 'package:car_tracker/services/trip/trip_management_service.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:car_tracker/services/trip/trip_leg_statistics.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter/material.dart';

/// What Trip Details reports back when it closes.
///
/// Trip History reloads on return regardless, so this only distinguishes a
/// deletion for callers that care.
enum TripDetailsResult { deleted }

/// X-axis basis shared by the speed and elevation charts.
enum ChartAxis { distance, time }

/// What the elevation section plots.
enum ElevationMode { elevation, gradient }

/// The GPS section states plainly that rejected fixes are unrecoverable.
///
/// Read from the registry rather than written inline, so this prose and the
/// definition sheet can never disagree.
String get _rejectedPointsNote {
  final definition = MetricDefinitions.of(MetricId.rejectedPoints);
  return '${definition.description} ${definition.caveat}';
}

class TripDetailsScreen extends StatefulWidget {
  const TripDetailsScreen({super.key, required this.trip});

  final Trip trip;

  @override
  State<TripDetailsScreen> createState() => _TripDetailsScreenState();
}

class _TripDetailsScreenState extends State<TripDetailsScreen> {
  /// The trip as currently shown. Metadata edits replace this without
  /// touching the route or re-running the analyzer.
  late Trip _trip = widget.trip;

  /// Collection ids this trip belongs to.
  Set<int> _collectionIds = <int>{};

  /// Analysis is computed once when the route loads and then held, so no
  /// statistics run during build.
  TripAnalysis? _analysis;
  List<LocationPoint> _route = const [];
  List<LocationPoint> _filteredRoute = const [];
  List<TripLegStatistics> _legs = const [];

  RouteView get _savedRoute => RouteView.forSavedRoute(
    _trip.savedRoute,
    hasRejectedPoints: _filteredRoute.length < _route.length,
  );

  bool _loading = true;
  Object? _error;

  RouteLayer _routeLayer = RouteLayer.filtered;
  ChartAxis _speedAxis = ChartAxis.distance;
  ChartAxis _elevationAxis = ChartAxis.distance;
  ElevationMode _elevationMode = ElevationMode.elevation;

  /// Cap on plotted vertices. Long drives are downsampled to this before paint.
  static const int _maxChartPoints = 240;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final tripId = widget.trip.id;

    try {
      final recorder = TripService.instance;
      final trip = tripId == null
          ? _trip
          : await recorder.getTrip(tripId) ?? _trip;
      final route = tripId == null
          ? <LocationPoint>[]
          : await recorder.getRoute(tripId);

      final legs = tripId == null
          ? <TripLegStatistics>[]
          : TripLegStatistics.calculate(
              await recorder.legsForTrip(tripId),
              route,
            );
      final vehicles = VehicleService.instance;
      final vehicleId = trip.vehicleId;
      final vehicle = vehicleId == null
          ? null
          : await vehicles.getVehicle(vehicleId);

      // Lifetime context for the vehicle section.
      final vehicleTrips = vehicleId == null || vehicle == null
          ? <Trip>[]
          : await vehicles.drivingTrips(vehicleId);

      final collectionIds = tripId == null
          ? <int>[]
          : await TripManagementService.instance.getCollectionIdsForTrip(
              tripId,
            );

      // Stops the recorder observed live. Trips recorded before stop
      // detection have none, and the analyzer reconstructs theirs instead.
      final stops = tripId == null
          ? <RecordedStop>[]
          : await TripService.instance.stopsForTrip(tripId);
      final stopThreshold = await TrackingSettingsService.instance
          .loadStopThreshold();

      if (!mounted) return;
      setState(() {
        _trip = trip;
        _legs = legs;
        _route = route;
        _filteredRoute = route.onRoute;
        _collectionIds = collectionIds.toSet();
        _analysis = const TripAnalyzer().analyze(
          trip: _trip,
          route: _filteredRoute,
          vehicle: vehicle,
          vehicleTrips: vehicleTrips,
          recordedStops: stops,
          stopThreshold: stopThreshold,
          excludeRouteGaps: legs.isNotEmpty,
          vehicleTripDistance: legs.isEmpty
              ? null
              : legs
                    .where(
                      (stat) =>
                          stat.leg.vehicleId != null &&
                          stat.leg.vehicleId == vehicleId,
                    )
                    .fold<double>(
                      0,
                      (distance, stat) => distance + stat.distance,
                    ),
        );
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _DetailHeader(
              trip: _trip,
              analysis: _analysis,
              onToggleFavorite: _toggleFavorite,
              onShowActions: _showActions,
            ),
            Expanded(child: _buildBody(colors)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(AppColorsData colors) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: DetailUnavailable(
            icon: Icons.error_outline_rounded,
            message: 'Could not load this trip: $_error',
          ),
        ),
      );
    }

    final analysis = _analysis;
    if (analysis == null) return const SizedBox.shrink();

    return ListView(
      padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: TripDetailHero(analysis: analysis),
        ),
        _buildOverview(analysis),
        if (_legs.isNotEmpty)
          TripLegsSection(trip: _trip, legs: _legs, onSaved: _load),
        // Directly under the headline figures: how the journey was travelled
        // is context for every number above it.
        if (_trip.isNavigation) _buildNavigationSection(),
        _buildNotesSection(),
        if (_route.isNotEmpty) _buildMap(analysis),
        if (_trip.endTime != null && _route.isNotEmpty && _trip.id != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.tune_rounded),
              label: const Text('Filter Saved Route'),
              onPressed: () async {
                final originalAvailable = _savedRoute.showsOriginal;
                final applied = await showPostFilterSheet(
                  context,
                  _trip.id!,
                  originalAvailable: originalAvailable,
                );
                if (mounted && applied == true) {
                  if (originalAvailable) _routeLayer = RouteLayer.both;
                  await _load();
                }
              },
            ),
          ),
        if (analysis.hasChartableData) _buildSpeedSection(analysis),
        if (analysis.hasChartableData) _buildElevationSection(analysis),
        _buildClimbSection(analysis),
        _buildStopsSection(analysis),
        _buildGpsSection(analysis),
        _buildVehicleSection(analysis),
      ],
    );
  }

  // ───────────────────────────────────────────────────────────────
  // Trip management
  // ───────────────────────────────────────────────────────────────

  /// Applies a metadata change. The analysis is intentionally left alone:
  /// none of these operations touch the route or any statistic.
  void _applyTrip(Trip? updated) {
    if (updated == null || !mounted) return;
    setState(() {
      _trip = updated;
    });
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: AppTypography.bodyMedium),
        behavior: SnackBarBehavior.floating,
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.buttonBR),
        margin: const EdgeInsets.all(AppSpacing.md),
      ),
    );
  }

  Future<void> _toggleFavorite() async {
    final next = !_trip.isFavorite;
    triggerHaptic(next ? HapticType.success : HapticType.lightImpact);

    final updated = await TripManagementService.instance.setFavorite(
      _trip,
      next,
    );
    _applyTrip(updated);
  }

  Future<void> _showActions() async {
    triggerHaptic(HapticType.lightImpact);

    final action = await showTripActionSheet(
      context,
      hasNotes: (_trip.notes ?? '').isNotEmpty,
      collectionCount: _collectionIds.length,
    );
    if (action == null || !mounted) return;

    switch (action) {
      case TripAction.share:
        await _shareTrip();
      case TripAction.rename:
        await _renameTrip();
      case TripAction.collections:
        await _editCollections();
      case TripAction.notes:
        await _editNotes();
      case TripAction.delete:
        await _deleteTrip();
    }
  }

  Future<void> _shareTrip() async {
    // The sheet owns format choice and the share/save split.
    await showTripExportSheet(context, trip: _trip);
  }

  Future<void> _renameTrip() async {
    final name = await showRenameTripDialog(context, currentName: _trip.name);
    if (name == null || !mounted) return;

    final updated = await TripManagementService.instance.rename(_trip, name);
    if (updated == null) {
      _showMessage('Trip name cannot be empty');
      return;
    }
    _applyTrip(updated);
  }

  Future<void> _editNotes() async {
    final result = await showNotesEditor(context, initialNotes: _trip.notes);
    if (result == null || !mounted) return;

    final updated = await TripManagementService.instance.setNotes(
      _trip,
      result.notes,
    );
    _applyTrip(updated);
  }

  Future<void> _editCollections() async {
    final tripId = _trip.id;
    if (tripId == null) return;

    final service = TripManagementService.instance;
    final collections = await service.getCollections();
    if (!mounted) return;

    final selected = await showCollectionPicker(
      context,
      collections: collections,
      selectedIds: _collectionIds,
    );
    if (selected == null || !mounted) return;

    await service.setCollectionsForTrip(
      tripId: tripId,
      collectionIds: selected,
    );
    if (!mounted) return;

    setState(() {
      _collectionIds = selected;
    });
  }

  Future<void> _deleteTrip() async {
    final tripId = _trip.id;
    if (tripId == null) return;

    final confirmed = await showDeleteConfirmation(
      context,
      title: 'Delete Trip',
      message:
          'Delete "${_trip.name.trim().isNotEmpty ? _trip.name.trim() : 'this trip'}"? '
          'Its route and statistics will be removed. This cannot be undone.',
    );
    if (!confirmed || !mounted) return;

    // Same service call the swipe-to-delete in Trip History uses, so the
    // deletion semantics stay identical.
    await TripService.instance.deleteTrip(tripId);
    if (!mounted) return;

    Navigator.of(context).pop(TripDetailsResult.deleted);
  }

  // ───────────────────────────────────────────────────────────────
  // Notes
  // ───────────────────────────────────────────────────────────────

  Widget _buildNotesSection() {
    final colors = AppColors.of(context);
    final notes = _trip.notes;
    final hasNotes = notes != null && notes.trim().isNotEmpty;

    return DetailSection(
      title: 'Note',
      trailing: SpringIconButton(
        icon: Icon(hasNotes ? Icons.edit_outlined : Icons.add_rounded),
        iconSize: AppSpacing.iconSm,
        tooltip: hasNotes ? 'Edit note' : 'Add note',
        semanticLabel: hasNotes ? 'Edit trip note' : 'Add trip note',
        showBackground: false,
        hapticType: HapticType.lightImpact,
        onPressed: _editNotes,
      ),
      child: hasNotes
          ? Align(
              alignment: Alignment.centerLeft,
              child: Text(
                notes.trim(),
                // Line breaks the user typed are preserved.
                style: AppTypography.bodyMedium.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            )
          : const DetailUnavailable(
              icon: Icons.sticky_note_2_outlined,
              message: 'No note yet. Add one to remember this drive.',
            ),
    );
  }

  // ───────────────────────────────────────────────────────────────
  // Navigation
  // ───────────────────────────────────────────────────────────────

  /// What the route promised, kept apart from what the drive delivered.
  ///
  /// A separate section rather than extra rows in Overview, and deliberately:
  /// every figure above is measured from GPS, and every figure here is an
  /// estimate a routing service made before the drive began. Mixing them
  /// would invite the two to be read as the same kind of number.
  Widget _buildNavigationSection() {
    final trip = _trip;
    final destination = trip.destination;

    return DetailSection(
      title: 'Navigation',
      subtitle: 'What the route planned. The figures above are what happened.',
      child: Column(
        children: [
          DetailMetricRow(
            label: 'Destination',
            value: trip.destinationName?.trim().isNotEmpty == true
                ? trip.destinationName!.trim()
                : (destination == null
                      ? TripDetailFormat.unavailable
                      : CoordinateParser.format(destination)),
          ),
          if (destination != null && trip.destinationName != null) ...[
            const DetailDivider(),
            DetailMetricRow(
              label: 'Coordinates',
              value: CoordinateParser.format(destination),
            ),
          ],
          const DetailDivider(),
          DetailMetricRow(
            label: 'Planned distance',
            metric: MetricId.plannedDistance,
            value: trip.plannedDistance == null
                ? TripDetailFormat.unavailable
                : TripDetailFormat.distanceValue(trip.plannedDistance!),
            unit: trip.plannedDistance == null ? null : 'km',
            source: MetricSource.recorded,
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Planned duration',
            metric: MetricId.plannedDuration,
            value: trip.plannedDuration == null
                ? TripDetailFormat.unavailable
                : TripDetailFormat.duration(
                    Duration(seconds: trip.plannedDuration!.round()),
                  ),
            source: MetricSource.recorded,
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Reroutes',
            metric: MetricId.rerouteCount,
            value: (trip.rerouteCount ?? 0).toString(),
            source: MetricSource.recorded,
          ),
        ],
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────
  // Overview
  // ───────────────────────────────────────────────────────────────

  Widget _buildOverview(TripAnalysis analysis) {
    final trip = _trip;
    final start = trip.startTime;
    final end = trip.endTime;

    return DetailSection(
      title: 'Overview',
      child: Column(
        children: [
          DetailMetricRow(
            label: 'Date',
            value: start == null
                ? TripDetailFormat.unavailable
                : TripDetailFormat.fullDate(start),
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Start time',
            value: start == null
                ? TripDetailFormat.unavailable
                : TripDetailFormat.time(start),
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'End time',
            value: end == null
                ? TripDetailFormat.unavailable
                : TripDetailFormat.time(end),
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Total duration',
            metric: MetricId.totalDuration,
            value: TripDetailFormat.duration(analysis.totalDuration),
            source: MetricSource.calculated,
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Moving duration',
            metric: MetricId.movingDuration,
            value: TripDetailFormat.duration(analysis.movingDuration),
            source: MetricSource.calculated,
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Stopped duration',
            metric: MetricId.stoppedDuration,
            value: TripDetailFormat.duration(analysis.stoppedDuration),
            source: MetricSource.calculated,
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Recorded points',
            metric: MetricId.pointCount,
            value: TripDetailFormat.count(analysis.pointCount),
          ),
        ],
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────
  // Map
  // ───────────────────────────────────────────────────────────────

  void _openFullScreenMap({
    required List<LocationPoint> original,
    required List<LocationPoint> filtered,
    required RouteLayer layer,
    required TripAnalysis analysis,
  }) {
    triggerHaptic(HapticType.lightImpact);

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TripMapScreen(
          rawPoints: original,
          filteredPoints: filtered,
          layer: layer,
          onLayerChanged: (value) {
            if (mounted) setState(() => _routeLayer = value);
          },
          analysis: analysis,
          title: _trip.name.trim().isNotEmpty ? _trip.name.trim() : null,
        ),
      ),
    );
  }

  Widget _buildMap(TripAnalysis analysis) {
    final savedRoute = _savedRoute;
    final original = savedRoute.showsOriginal
        ? _route
        : const <LocationPoint>[];
    final filtered = savedRoute.showsFiltered
        ? _filteredRoute
        : const <LocationPoint>[];
    final canCompare = original.isNotEmpty && filtered.isNotEmpty;
    final layer = canCompare
        ? _routeLayer
        : (original.isNotEmpty ? RouteLayer.raw : RouteLayer.filtered);

    return DetailSection(
      title: 'Route',
      padded: false,
      child: Column(
        children: [
          if (canCompare)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.tight),
              child: RouteViewSelector(
                view: layer.view,
                onChanged: (value) {
                  setState(() => _routeLayer = RouteLayer.fromView(value));
                },
              ),
            ),
          TripRouteMap(
            rawPoints: original,
            filteredPoints: filtered,
            layer: layer,
            // The same stops the section below lists, pinned on the route.
            stops: analysis.stops.stops,
            cornerAction: MapCornerAction(
              icon: Icons.crop_free_rounded,
              tooltip: 'Open full-screen map',
              semanticLabel: 'Open full-screen map',
              onPressed: () => _openFullScreenMap(
                original: original,
                filtered: filtered,
                layer: layer,
                analysis: analysis,
              ),
            ),
          ),
          RouteMapLegend(layer: layer),
        ],
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────
  // Charts
  // ───────────────────────────────────────────────────────────────

  /// Long trips switch the time axis from minutes to hours so tick labels stay
  /// short instead of running to "180", "210", "240".
  bool _useHours(TripAnalysis analysis) =>
      analysis.totalDuration.inMinutes >= 100;

  ({double divisor, String unit}) _timeAxis(TripAnalysis analysis) =>
      _useHours(analysis)
      ? (divisor: 3600.0, unit: 'h')
      : (divisor: 60.0, unit: 'min');

  /// Converts a sample's position to the current x axis, in display units.
  double _xValue(TripSample sample, ChartAxis axis, double timeDivisor) {
    return axis == ChartAxis.distance
        ? sample.cumulativeDistance / 1000.0
        : sample.elapsedSeconds / timeDivisor;
  }

  String _xPointLabel(TripSample sample, ChartAxis axis) {
    return axis == ChartAxis.distance
        ? '${(sample.cumulativeDistance / 1000.0).toStringAsFixed(1)} km'
        : TripDetailFormat.clock(
            Duration(seconds: sample.elapsedSeconds.round()),
          );
  }

  ChartSeries _buildSeries({
    required TripAnalysis analysis,
    required ChartAxis axis,
    required double Function(TripSample) valueOf,
    required String unit,
  }) {
    final time = _timeAxis(analysis);
    final points = <ChartPoint>[];

    for (final sample in analysis.samples) {
      final value = valueOf(sample);
      if (!value.isFinite) continue;

      final x = _xValue(sample, axis, time.divisor);
      if (!x.isFinite) continue;

      points.add(ChartPoint(x: x, y: value, label: _xPointLabel(sample, axis)));
    }

    return ChartSeries(
      points: ChartSeries.downsample(points, _maxChartPoints),
      unit: unit,
      xUnit: axis == ChartAxis.distance ? 'km' : time.unit,
      xLabel: axis == ChartAxis.distance ? 'Distance' : 'Time',
    );
  }

  Widget _buildAxisControl(ChartAxis value, ValueChanged<ChartAxis> onChanged) {
    return DetailSegmentedControl<ChartAxis>(
      values: const [ChartAxis.distance, ChartAxis.time],
      labels: const ['Distance', 'Time'],
      selected: value,
      onChanged: (next) {
        triggerHaptic(HapticType.selectionClick);
        onChanged(next);
      },
    );
  }

  Widget _buildSpeedSection(TripAnalysis analysis) {
    final colors = AppColors.of(context);

    final series = _buildSeries(
      analysis: analysis,
      axis: _speedAxis,
      valueOf: (s) => s.speed * 3.6,
      unit: 'km/h',
    );

    return DetailSection(
      title: 'Speed',
      subtitle: 'Tap or drag the chart to inspect',
      trailing: _buildAxisControl(
        _speedAxis,
        (value) => setState(() => _speedAxis = value),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TripLineChart(
            series: series,
            lineColor: colors.brand,
            showMovingAverage: true,
          ),
          const SizedBox(height: AppSpacing.md),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Median speed',
            metric: MetricId.medianSpeed,
            value: TripDetailFormat.speedValue(analysis.speed.median),
            unit: 'km/h',
            source: MetricSource.calculated,
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: '85th percentile',
            metric: MetricId.percentile85Speed,
            value: TripDetailFormat.speedValue(analysis.speed.percentile85),
            unit: 'km/h',
            source: MetricSource.calculated,
          ),
        ],
      ),
    );
  }

  Widget _buildElevationSection(TripAnalysis analysis) {
    final colors = AppColors.of(context);
    final isGradient = _elevationMode == ElevationMode.gradient;

    if (!analysis.elevation.isReliable) {
      return const DetailSection(
        title: 'Elevation',
        child: DetailUnavailable(
          message:
              'Not enough points to build a reliable elevation profile for this trip.',
        ),
      );
    }

    final series = isGradient
        ? _buildGradientSeries(analysis)
        : _buildSeries(
            analysis: analysis,
            axis: _elevationAxis,
            valueOf: (s) => s.smoothedAltitude,
            unit: 'm',
          );

    return DetailSection(
      title: 'Elevation',
      subtitle: isGradient
          ? 'Grade smoothed over ${TripAnalyzer.minGradientDistance.round()} m segments'
          : 'Altitude smoothed to suppress GPS noise',
      trailing: _buildAxisControl(
        _elevationAxis,
        (value) => setState(() => _elevationAxis = value),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (analysis.gradient.isReliable)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.buttonCardGap),
              child: DetailSegmentedControl<ElevationMode>(
                values: const [ElevationMode.elevation, ElevationMode.gradient],
                labels: const ['Elevation', 'Gradient'],
                selected: _elevationMode,
                onChanged: (value) {
                  triggerHaptic(HapticType.selectionClick);
                  setState(() => _elevationMode = value);
                },
              ),
            ),
          TripLineChart(
            series: series,
            lineColor: isGradient ? colors.warning : colors.success,
          ),
          const SizedBox(height: AppSpacing.md),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Start elevation',
            metric: MetricId.startElevation,
            value: TripDetailFormat.metres(analysis.elevation.start),
            unit: 'm',
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'End elevation',
            metric: MetricId.endElevation,
            value: TripDetailFormat.metres(analysis.elevation.end),
            unit: 'm',
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Minimum',
            metric: MetricId.minElevation,
            value: TripDetailFormat.metres(analysis.elevation.min),
            unit: 'm',
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Maximum',
            metric: MetricId.maxElevation,
            value: TripDetailFormat.metres(analysis.elevation.max),
            unit: 'm',
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Net change',
            metric: MetricId.netElevation,
            value: TripDetailFormat.signedMetres(analysis.elevation.net),
            unit: 'm',
            source: MetricSource.calculated,
          ),
        ],
      ),
    );
  }

  /// Per-segment grade, computed off the smoothed altitude series.
  ChartSeries _buildGradientSeries(TripAnalysis analysis) {
    final samples = analysis.samples;
    final time = _timeAxis(analysis);
    final points = <ChartPoint>[];

    var anchor = 0;
    for (var i = 1; i < samples.length; i++) {
      final run =
          samples[i].cumulativeDistance - samples[anchor].cumulativeDistance;
      if (run < TripAnalyzer.minGradientDistance) continue;

      final rise =
          samples[i].smoothedAltitude - samples[anchor].smoothedAltitude;
      final grade = (rise / run) * 100;
      anchor = i;

      if (!grade.isFinite || grade.abs() > TripAnalyzer.maxPlausibleGradient) {
        continue;
      }

      final x = _xValue(samples[i], _elevationAxis, time.divisor);
      if (!x.isFinite) continue;

      points.add(
        ChartPoint(
          x: x,
          y: grade,
          label: _xPointLabel(samples[i], _elevationAxis),
        ),
      );
    }

    return ChartSeries(
      points: ChartSeries.downsample(points, _maxChartPoints),
      unit: '%',
      xUnit: _elevationAxis == ChartAxis.distance ? 'km' : time.unit,
      xLabel: _elevationAxis == ChartAxis.distance ? 'Distance' : 'Time',
    );
  }

  // ───────────────────────────────────────────────────────────────
  // Climb / descent
  // ───────────────────────────────────────────────────────────────

  Widget _buildClimbSection(TripAnalysis analysis) {
    final colors = AppColors.of(context);
    final elevation = analysis.elevation;
    final gradient = analysis.gradient;

    if (!elevation.isReliable) {
      return const DetailSection(
        title: 'Climb & descent',
        child: DetailUnavailable(
          message: 'Too few points to separate real climbs from GPS drift.',
        ),
      );
    }

    return DetailSection(
      title: 'Climb & descent',
      child: Column(
        children: [
          DetailMetricRow(
            label: 'Total ascent',
            metric: MetricId.ascent,
            value: TripDetailFormat.metres(elevation.ascent),
            unit: 'm',
            source: MetricSource.calculated,
            valueColor: colors.success,
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Total descent',
            metric: MetricId.descent,
            value: TripDetailFormat.metres(elevation.descent),
            unit: 'm',
            source: MetricSource.calculated,
            valueColor: colors.error,
          ),
          const DetailDivider(),
          if (gradient.isReliable) ...[
            DetailMetricRow(
              label: 'Max uphill grade',
              metric: MetricId.maxUphillGradient,
              value: TripDetailFormat.percent(gradient.maxUphill),
              unit: '%',
              source: MetricSource.calculated,
            ),
            const DetailDivider(),
            DetailMetricRow(
              label: 'Max downhill grade',
              metric: MetricId.maxDownhillGradient,
              value: TripDetailFormat.percent(gradient.maxDownhill),
              unit: '%',
              source: MetricSource.calculated,
            ),
            const DetailDivider(),
            DetailMetricRow(
              label: 'Avg uphill grade',
              metric: MetricId.averageUphillGradient,
              value: TripDetailFormat.percent(gradient.averageUphill),
              unit: '%',
              source: MetricSource.calculated,
            ),
            const DetailDivider(),
            DetailMetricRow(
              label: 'Avg downhill grade',
              metric: MetricId.averageDownhillGradient,
              value: TripDetailFormat.percent(gradient.averageDownhill),
              unit: '%',
              source: MetricSource.calculated,
            ),
          ] else
            const DetailUnavailable(
              message:
                  'No segment was long enough to measure a trustworthy gradient.',
            ),
        ],
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────
  // Stops
  // ───────────────────────────────────────────────────────────────

  Widget _buildStopsSection(TripAnalysis analysis) {
    final stops = analysis.stops;
    final threshold = TrackingSettingsService.describe(stops.threshold);

    if (stops.count == 0) {
      return DetailSection(
        title: 'Stops',
        child: DetailUnavailable(
          icon: Icons.local_parking_outlined,
          message: switch (stops.source) {
            StopSource.none =>
              'No stops on this trip: the vehicle never stood still for '
                  'longer than $threshold.',
            _ =>
              'This trip was recorded before the app detected stops, and its '
                  'route shows no stationary period longer than $threshold.',
          },
        ),
      );
    }

    return DetailSection(
      title: 'Stops',
      subtitle: stops.source == StopSource.recorded
          ? 'Stationary for longer than $threshold'
          : 'Reconstructed from the stored route',
      child: Column(
        children: [
          DetailMetricRow(
            label: 'Stops',
            metric: MetricId.stopCount,
            value: TripDetailFormat.count(stops.count),
            source: stops.source == StopSource.recorded
                ? MetricSource.recorded
                : MetricSource.calculated,
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Time stopped at stops',
            metric: MetricId.totalStopped,
            value: TripDetailFormat.duration(stops.totalStopped),
            source: MetricSource.calculated,
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Longest stop',
            metric: MetricId.longestStop,
            value: TripDetailFormat.duration(stops.longest),
            source: MetricSource.calculated,
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Average stop',
            metric: MetricId.averageStop,
            value: TripDetailFormat.duration(stops.average),
            source: MetricSource.calculated,
          ),
          const SizedBox(height: AppSpacing.tight),
          const DetailDivider(),
          const SizedBox(height: AppSpacing.tight),
          for (var i = 0; i < stops.stops.length; i++)
            StopRow(
              index: i + 1,
              stop: stops.stops[i],
              onTap: () =>
                  showStopDetail(context, index: i + 1, stop: stops.stops[i]),
            ),
        ],
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────
  // GPS quality
  // ───────────────────────────────────────────────────────────────

  Widget _buildGpsSection(TripAnalysis analysis) {
    final gps = analysis.gps;
    final observed = _trip.observedPointCount;

    if (gps.storedPoints == 0) {
      return DetailSection(
        title: 'GPS quality',
        child: DetailUnavailable(
          message: _route.isEmpty
              ? 'No points were stored for this trip.'
              : 'No GPS fixes were accepted for trip statistics.',
        ),
      );
    }

    return DetailSection(
      title: 'GPS quality',
      child: Column(
        children: [
          DetailMetricRow(
            // Same number as the Overview row, so it shares its definition.
            label: 'Recorded points',
            metric: MetricId.pointCount,
            value: TripDetailFormat.count(gps.storedPoints),
          ),
          const DetailDivider(),
          // Only trips recorded since the counter existed can answer this.
          if (observed != null) ...[
            DetailMetricRow(
              label: 'Fixes observed',
              metric: MetricId.observedFixes,
              value: TripDetailFormat.count(observed),
            ),
            const DetailDivider(),
            DetailMetricRow(
              label: 'Kept for the route',
              metric: MetricId.usableFixShare,
              value: observed == 0
                  ? TripDetailFormat.unavailable
                  : (gps.storedPoints / observed * 100).toStringAsFixed(0),
              unit: observed == 0 ? null : '%',
              source: MetricSource.calculated,
            ),
            const DetailDivider(),
          ],
          DetailMetricRow(
            label: 'Average accuracy',
            metric: MetricId.averageAccuracy,
            value: TripDetailFormat.metres(gps.averageAccuracy, decimals: 1),
            unit: 'm',
            source: MetricSource.calculated,
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Best accuracy',
            metric: MetricId.bestAccuracy,
            value: TripDetailFormat.metres(gps.bestAccuracy, decimals: 1),
            unit: 'm',
            source: MetricSource.calculated,
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Worst accuracy',
            metric: MetricId.worstAccuracy,
            value: TripDetailFormat.metres(gps.worstAccuracy, decimals: 1),
            unit: 'm',
            source: MetricSource.calculated,
          ),
          const DetailDivider(),
          if (gps.averageVerticalAccuracy != null)
            DetailMetricRow(
              label: 'Avg vertical accuracy',
              metric: MetricId.verticalAccuracy,
              value: TripDetailFormat.metres(
                gps.averageVerticalAccuracy!,
                decimals: 1,
              ),
              unit: 'm',
              source: MetricSource.calculated,
            )
          else
            const DetailUnavailable(
              message: 'This device did not report vertical accuracy.',
            ),
          const DetailDivider(),
          if (observed == null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.buttonCardGap),
              child: DetailUnavailable(
                // Sourced from the registry so the wording cannot drift from
                // the definition shown elsewhere.
                message: _rejectedPointsNote,
              ),
            ),
        ],
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────
  // Vehicle
  // ───────────────────────────────────────────────────────────────

  Widget _buildVehicleSection(TripAnalysis analysis) {
    final vehicle = analysis.vehicle;

    if (vehicle == null) {
      return const DetailSection(
        title: 'Vehicle',
        child: DetailUnavailable(
          message: 'The vehicle for this trip is no longer available.',
        ),
      );
    }

    return DetailSection(
      title: 'Vehicle',
      subtitle: vehicle.vehicle.name,
      child: Column(
        children: [
          DetailMetricRow(
            label: 'Distance this trip',
            metric: MetricId.totalDistance,
            value: TripDetailFormat.distanceValue(analysis.totalDistance),
            unit: 'km',
            source: MetricSource.calculated,
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Lifetime distance',
            metric: MetricId.lifetimeDistance,
            value: TripDetailFormat.distanceValue(vehicle.lifetimeDistance),
            unit: 'km',
            source: MetricSource.calculated,
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Total trips',
            metric: MetricId.lifetimeTripCount,
            value: TripDetailFormat.count(vehicle.tripCount),
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Lifetime driving time',
            metric: MetricId.lifetimeDrivingTime,
            value: TripDetailFormat.duration(vehicle.lifetimeDrivingTime),
            source: MetricSource.calculated,
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Average trip distance',
            metric: MetricId.averageTripDistance,
            value: TripDetailFormat.distanceValue(vehicle.averageTripDistance),
            unit: 'km',
            source: MetricSource.calculated,
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Longest trip',
            metric: MetricId.longestTrip,
            value: TripDetailFormat.distanceValue(vehicle.longestTripDistance),
            unit: 'km',
            source: MetricSource.calculated,
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Lifetime average speed',
            metric: MetricId.lifetimeAverageSpeed,
            value: TripDetailFormat.speedValue(vehicle.lifetimeAverageSpeed),
            unit: 'km/h',
            source: MetricSource.calculated,
          ),
          const DetailDivider(),
          _buildFuel(vehicle),
        ],
      ),
    );
  }

  Widget _buildFuel(VehicleAnalysis vehicle) {
    if (!vehicle.hasFuelEconomy) {
      return const Padding(
        padding: EdgeInsets.only(top: AppSpacing.buttonCardGap),
        child: DetailUnavailable(
          icon: Icons.local_gas_station_outlined,
          message:
              'Fuel data not available. Add a fuel economy for this vehicle in '
              'Settings to see estimated consumption.',
        ),
      );
    }

    return Column(
      children: [
        DetailMetricRow(
          label: 'Fuel this trip',
          metric: MetricId.estimatedFuelConsumed,
          value: TripDetailFormat.litres(vehicle.tripFuelLitres!),
          unit: 'L',
          source: MetricSource.estimated,
        ),
        const DetailDivider(),
        DetailMetricRow(
          label: 'Lifetime fuel',
          metric: MetricId.estimatedFuelConsumed,
          value: TripDetailFormat.litres(vehicle.lifetimeFuelLitres!),
          unit: 'L',
          source: MetricSource.estimated,
        ),
        const DetailDivider(),
        if (vehicle.hasFuelCost) ...[
          DetailMetricRow(
            label: 'Fuel cost this trip',
            metric: MetricId.estimatedFuelCost,
            value: TripDetailFormat.currency(vehicle.tripFuelCost!),
            source: MetricSource.estimated,
          ),
          const DetailDivider(),
          DetailMetricRow(
            label: 'Lifetime fuel cost',
            metric: MetricId.estimatedFuelCost,
            value: TripDetailFormat.currency(vehicle.lifetimeFuelCost!),
            source: MetricSource.estimated,
          ),
        ] else
          const Padding(
            padding: EdgeInsets.only(top: AppSpacing.buttonCardGap),
            child: DetailUnavailable(
              icon: Icons.payments_outlined,
              message:
                  'Fuel cost not available. Add a fuel price for this vehicle '
                  'in Settings.',
            ),
          ),
      ],
    );
  }
}

/// Back control plus trip identity. Stays pinned while the body scrolls.
class _DetailHeader extends StatelessWidget {
  const _DetailHeader({
    required this.trip,
    required this.analysis,
    required this.onToggleFavorite,
    required this.onShowActions,
  });

  final Trip trip;
  final VoidCallback onToggleFavorite;
  final VoidCallback onShowActions;
  final TripAnalysis? analysis;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final start = trip.startTime ?? trip.createdAt;
    final end = trip.endTime;

    final title = trip.name.trim().isNotEmpty
        ? trip.name.trim()
        : TripDetailFormat.fullDate(start);

    final timeRange = end != null
        ? '${TripDetailFormat.time(start)} – ${TripDetailFormat.time(end)}'
        : TripDetailFormat.time(start);

    final vehicleName = analysis?.vehicle?.vehicle.name;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.tight,
        AppSpacing.tight,
        AppSpacing.md,
        AppSpacing.buttonCardGap,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SpringIconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded),
            iconSize: AppSpacing.iconSm,
            tooltip: 'Back to Trips',
            semanticLabel: 'Back to Trips',
            showBackground: false,
            hapticType: HapticType.lightImpact,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: AppTypography.headlineLarge.copyWith(
                      color: colors.textPrimary,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${TripDetailFormat.fullDate(start)} · $timeRange',
                  style: AppTypography.bodySmall.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                if (vehicleName != null) ...[
                  const SizedBox(height: AppSpacing.tight),
                  _VehicleChip(name: vehicleName),
                ],
              ],
            ),
          ),
          // Favourite is a first-class control; everything else lives behind
          // the overflow so the header stays quiet.
          SpringIconButton(
            icon: Icon(
              trip.isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
            ),
            iconSize: AppSpacing.iconMd,
            tooltip: trip.isFavorite
                ? 'Remove from Favorites'
                : 'Add to Favorites',
            semanticLabel: trip.isFavorite
                ? 'Remove from Favorites'
                : 'Add to Favorites',
            selected: trip.isFavorite,
            showBackground: false,
            foregroundColor: trip.isFavorite ? colors.warning : null,
            selectedForegroundColor: colors.warning,
            onPressed: onToggleFavorite,
          ),
          SpringIconButton(
            icon: const Icon(Icons.more_horiz_rounded),
            iconSize: AppSpacing.iconMd,
            tooltip: 'Trip options',
            semanticLabel: 'Trip options',
            showBackground: false,
            onPressed: onShowActions,
          ),
        ],
      ),
    );
  }
}

class _VehicleChip extends StatelessWidget {
  const _VehicleChip({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.tight,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: colors.brandSoft,
        borderRadius: AppRadii.chipBR,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.directions_car_rounded,
            size: AppSpacing.iconXs,
            color: colors.brand,
          ),
          const SizedBox(width: AppSpacing.xs + 2),
          Flexible(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.labelSmall.copyWith(color: colors.brand),
            ),
          ),
        ],
      ),
    );
  }
}
