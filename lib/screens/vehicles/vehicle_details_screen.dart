import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/trip_analysis.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/screens/trip_details/widgets/detail_section.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_detail_format.dart';
import 'package:car_tracker/screens/vehicles/vehicle_editor_screen.dart';
import 'package:car_tracker/screens/vehicles/widgets/vehicle_stat_grid.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter/material.dart';

/// Profile and lifetime statistics for one vehicle.
///
/// Reuses the Trip Details section widgets so it sits naturally beside Trip
/// History and Trip Details rather than introducing a new visual language.
class VehicleDetailsScreen extends StatefulWidget {
  const VehicleDetailsScreen({
    super.key,
    required this.vehicle,
    this.analysis,
  });

  final Vehicle vehicle;

  /// Pre-computed statistics. Supplying these skips the service call, which
  /// lets the screen be rendered in tests without a database.
  final VehicleAnalysis? analysis;

  @override
  State<VehicleDetailsScreen> createState() => _VehicleDetailsScreenState();
}

class _VehicleDetailsScreenState extends State<VehicleDetailsScreen> {
  late Vehicle _vehicle = widget.vehicle;

  /// Computed once per load, never during build.
  late VehicleAnalysis? _analysis = widget.analysis;
  late bool _loading = widget.analysis == null;
  Object? _error;

  /// True when anything changed, so Settings knows to reload on pop.
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    if (widget.analysis == null) _load();
  }

  Future<void> _load() async {
    // Statistics are produced once here by the service and then held; build
    // never aggregates.
    try {
      final service = VehicleService.instance;
      final id = _vehicle.id;

      final refreshed = id == null
          ? _vehicle
          : (await service.getVehicle(id) ?? _vehicle);
      final analysis = await service.analyze(refreshed);

      if (!mounted) return;
      setState(() {
        _vehicle = refreshed;
        _analysis = analysis;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      // Without this the screen would sit on a spinner forever.
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _edit() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => VehicleEditorScreen(vehicle: _vehicle),
      ),
    );
    if (saved != true || !mounted) return;

    _changed = true;
    setState(() => _loading = true);
    await _load();
  }

  Future<void> _toggleDefault() async {
    final id = _vehicle.id;
    if (id == null) return;

    triggerHaptic(HapticType.selectionClick);

    final service = VehicleService.instance;
    if (_vehicle.isDefault) {
      await service.clearDefaultVehicle();
    } else {
      await service.setDefaultVehicle(id);
    }

    _changed = true;
    if (!mounted) return;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {},
      child: Scaffold(
        backgroundColor: colors.background,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _Header(
                vehicle: _vehicle,
                onBack: () => Navigator.of(context).pop(_changed),
                onEdit: _edit,
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _buildBody(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: DetailUnavailable(
            icon: Icons.error_outline_rounded,
            message: 'Could not load this vehicle: $_error',
          ),
        ),
      );
    }

    final analysis = _analysis;
    if (analysis == null) return const SizedBox.shrink();

    // Statistics lead, because they are what the page is for; the profile
    // fields sit underneath as reference.
    return ListView(
      padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
      children: [
        _buildLifetimeStatistics(analysis),
        _buildRecords(analysis),
        _buildFuelAndEfficiency(analysis),
        _buildInformation(),
        _buildPreferences(),
      ],
    );
  }

  // ───────────────────────────────────────────────────────────────
  // Statistics
  // ───────────────────────────────────────────────────────────────

  Widget _buildLifetimeStatistics(VehicleAnalysis a) {
    if (!a.hasTrips) {
      return DetailSection(
        title: 'Lifetime statistics',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const DetailUnavailable(
              icon: Icons.route_outlined,
              message: 'No trips recorded yet for this vehicle.',
            ),
            const SizedBox(height: AppSpacing.md),
            // Real zeros, never NaN from dividing by no trips.
            VehicleStatGrid(
              stats: const [
                VehicleStat(value: '0', label: 'Distance', unit: 'km'),
                VehicleStat(value: '0', label: 'Trips'),
              ],
            ),
          ],
        ),
      );
    }

    return DetailSection(
      title: 'Lifetime statistics',
      subtitle: 'Across all recorded trips',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          VehicleHeroStat(
            stat: VehicleStat(
              value: TripDetailFormat.distanceValue(a.lifetimeDistance),
              unit: 'km',
              label: 'Distance',
              source: MetricSource.calculated,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          VehicleStatGrid(
            stats: [
              VehicleStat(
                value: TripDetailFormat.count(a.tripCount),
                label: a.tripCount == 1 ? 'Trip' : 'Trips',
              ),
              VehicleStat(
                value: TripDetailFormat.clock(a.lifetimeDrivingTime),
                label: 'Driving time',
                source: MetricSource.calculated,
              ),
              VehicleStat(
                value: TripDetailFormat.distanceValue(a.averageTripDistance),
                unit: 'km',
                label: 'Average trip',
                source: MetricSource.calculated,
              ),
              VehicleStat(
                value: TripDetailFormat.speedValue(a.lifetimeAverageSpeed),
                unit: 'km/h',
                label: 'Average speed',
                source: MetricSource.calculated,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRecords(VehicleAnalysis a) {
    if (!a.hasTrips) {
      return const DetailSection(
        title: 'Records',
        child: DetailUnavailable(
          message: 'Records appear once this vehicle has recorded a trip.',
        ),
      );
    }

    return DetailSection(
      title: 'Records',
      child: VehicleStatGrid(
        stats: [
          VehicleStat(
            value: TripDetailFormat.distanceValue(a.longestTripDistance),
            unit: 'km',
            label: 'Longest trip',
            source: MetricSource.calculated,
          ),
          VehicleStat(
            // A dash rather than a zero when no trip recorded a speed.
            value: a.topSpeed == null
                ? TripDetailFormat.unavailable
                : TripDetailFormat.speedValue(a.topSpeed!),
            unit: a.topSpeed == null ? null : 'km/h',
            label: 'Top speed',
            source: MetricSource.recorded,
          ),
          VehicleStat(
            value: a.highestElevation == null
                ? TripDetailFormat.unavailable
                : TripDetailFormat.metres(a.highestElevation!),
            unit: a.highestElevation == null ? null : 'm',
            label: 'Highest elevation',
            source: MetricSource.recorded,
          ),
        ],
      ),
    );
  }

  Widget _buildFuelAndEfficiency(VehicleAnalysis a) {
    final v = _vehicle;
    final economy = v.displayFuelEconomy;
    final isElectric = v.fuelType == FuelType.electric;

    if (isElectric) {
      return const DetailSection(
        title: 'Fuel & efficiency',
        child: DetailUnavailable(
          icon: Icons.electric_bolt_outlined,
          message:
              'This vehicle is electric, so litre-based fuel estimates do not '
              'apply.',
        ),
      );
    }

    if (economy == null) {
      return const DetailSection(
        title: 'Fuel & efficiency',
        child: DetailUnavailable(
          icon: Icons.local_gas_station_outlined,
          message:
              'Fuel economy not configured. Add one in Edit to see estimated '
              'consumption and cost.',
        ),
      );
    }

    return DetailSection(
      title: 'Fuel & efficiency',
      subtitle: 'Estimates are inferred from your settings, not measured',
      child: VehicleStatGrid(
        stats: [
          VehicleStat(
            value: economy.toStringAsFixed(1),
            unit: v.fuelEconomyUnit.label,
            label: 'Configured economy',
          ),
          if (v.tankCapacity != null)
            VehicleStat(
              value: TripDetailFormat.metres(v.tankCapacity!, decimals: 0),
              unit: 'L',
              label: 'Tank capacity',
            ),
          if (a.lifetimeFuelLitres != null)
            VehicleStat(
              value: TripDetailFormat.litres(a.lifetimeFuelLitres!),
              unit: 'L',
              label: 'Fuel consumed',
              source: MetricSource.estimated,
            ),
          if (a.lifetimeFuelCost != null)
            VehicleStat(
              value: TripDetailFormat.currency(a.lifetimeFuelCost!),
              label: 'Fuel cost',
              source: MetricSource.estimated,
            ),
        ],
      ),
    );
  }

  Widget _buildInformation() {
    final v = _vehicle;

    final rows = <Widget>[
      if (v.hasDescriptor)
        DetailMetricRow(label: 'Vehicle', value: v.descriptor),
      if (v.registration != null)
        DetailMetricRow(label: 'Registration', value: v.registration!),
      if (v.color != null) DetailMetricRow(label: 'Color', value: v.color!),
      if (v.fuelType != null)
        DetailMetricRow(label: 'Fuel type', value: v.fuelType!.label),
      if (v.transmission != null)
        DetailMetricRow(label: 'Transmission', value: v.transmission!.label),
      if (v.driveType != null)
        DetailMetricRow(label: 'Drive', value: v.driveType!.label),
      if (v.fuelPricePerLitre != null)
        DetailMetricRow(
          label: 'Fuel price',
          value: TripDetailFormat.currency(v.fuelPricePerLitre!),
          unit: 'per L',
        ),
      if (v.odometer != null)
        DetailMetricRow(
          label: 'Odometer',
          value: TripDetailFormat.metres(v.odometer!, decimals: 0),
          unit: 'km',
          source: MetricSource.recorded,
        ),
    ];

    return DetailSection(
      title: 'Vehicle information',
      child: rows.isEmpty
          ? const DetailUnavailable(
              message: 'No details set yet. Use Edit to add them.',
            )
          : _rows(rows),
    );
  }

  // ───────────────────────────────────────────────────────────────

  Widget _buildPreferences() {
    final colors = AppColors.of(context);
    final isDefault = _vehicle.isDefault;

    return DetailSection(
      title: 'Preferences',
      child: Semantics(
        button: true,
        label: isDefault
            ? 'Remove as default vehicle'
            : 'Set as default vehicle',
        excludeSemantics: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: _toggleDefault,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Default vehicle',
                          style: AppTypography.bodyMedium.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isDefault
                              ? 'Pre-selected when starting a trip'
                              : 'Not the default',
                          style: AppTypography.bodySmall.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch.adaptive(
                    value: isDefault,
                    onChanged: (_) => _toggleDefault(),
                    activeTrackColor: colors.brand,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _rows(List<Widget> rows) {
    return Column(
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const DetailDivider(),
          rows[i],
        ],
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.vehicle,
    required this.onBack,
    required this.onEdit,
  });

  final Vehicle vehicle;
  final VoidCallback onBack;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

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
            tooltip: 'Back',
            semanticLabel: 'Back to Settings',
            showBackground: false,
            hapticType: HapticType.lightImpact,
            onPressed: onBack,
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
                    vehicle.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.headlineLarge.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                if (vehicle.hasDescriptor) ...[
                  const SizedBox(height: 2),
                  Text(
                    vehicle.descriptor,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodySmall.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
                if (vehicle.isDefault) ...[
                  const SizedBox(height: AppSpacing.tight),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.tight,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: colors.brandSoft,
                      borderRadius: AppRadii.chipBR,
                    ),
                    child: Text(
                      'DEFAULT',
                      style: AppTypography.labelSmall.copyWith(
                        color: colors.brand,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          SpringIconButton(
            icon: const Icon(Icons.edit_outlined),
            iconSize: AppSpacing.iconMd,
            tooltip: 'Edit vehicle',
            semanticLabel: 'Edit vehicle',
            showBackground: false,
            onPressed: onEdit,
          ),
        ],
      ),
    );
  }
}
