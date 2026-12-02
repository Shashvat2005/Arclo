import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/metric_definition.dart';
import 'package:car_tracker/models/fuel_entry.dart';
import 'package:car_tracker/models/odometer_reading.dart';
import 'package:car_tracker/models/trip_analysis.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/screens/trip_details/widgets/detail_section.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_detail_format.dart';
import 'package:car_tracker/screens/vehicles/vehicle_editor_screen.dart';
import 'package:car_tracker/screens/vehicles/widgets/add_fuel_sheet.dart';
import 'package:car_tracker/screens/vehicles/widgets/vehicle_stat_grid.dart';
import 'package:car_tracker/services/vehicle/fuel_service.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter/material.dart';

/// Profile and lifetime statistics for one vehicle.
///
/// Reuses the Trip Details section widgets so it sits naturally beside Trip
/// History and Trip Details rather than introducing a new visual language.
class VehicleDetailsScreen extends StatefulWidget {
  const VehicleDetailsScreen({super.key, required this.vehicle, this.analysis});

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

  /// Recorded fuel history, newest first. Loaded once, never in build.
  List<FuelEntry> _fuelEntries = const [];
  List<OdometerReading> _odometerReadings = const [];
  double? _odometerFloor;
  double? _measuredEconomy;

  /// How many rows each history section shows before it gets noisy.
  static const int _historyLimit = 5;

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

      final fuel = FuelService.instance;
      final entries = id == null
          ? <FuelEntry>[]
          : await fuel.getFuelEntries(id);
      final measured = id == null
          ? null
          : await fuel.measuredEconomy(id, entries);
      final readings = id == null
          ? <OdometerReading>[]
          : await fuel.getOdometerReadings(id, limit: _historyLimit);
      final floor = id == null ? null : await fuel.currentOdometerFloor(id);

      if (!mounted) return;
      setState(() {
        _vehicle = refreshed;
        _analysis = analysis;
        _fuelEntries = entries.take(_historyLimit).toList();
        _measuredEconomy = measured;
        _odometerReadings = readings;
        _odometerFloor = floor;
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
      MaterialPageRoute(builder: (_) => VehicleEditorScreen(vehicle: _vehicle)),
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
        _buildFuelLog(),
        _buildOdometer(),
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
              metric: MetricId.lifetimeDistance,
              source: MetricSource.calculated,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          VehicleStatGrid(
            stats: [
              VehicleStat(
                value: TripDetailFormat.count(a.tripCount),
                label: a.tripCount == 1 ? 'Trip' : 'Trips',
                metric: MetricId.lifetimeTripCount,
              ),
              VehicleStat(
                value: TripDetailFormat.clock(a.lifetimeDrivingTime),
                label: 'Driving time',
                metric: MetricId.lifetimeDrivingTime,
                source: MetricSource.calculated,
              ),
              VehicleStat(
                value: TripDetailFormat.distanceValue(a.averageTripDistance),
                unit: 'km',
                label: 'Average trip',
                metric: MetricId.averageTripDistance,
                source: MetricSource.calculated,
              ),
              VehicleStat(
                value: TripDetailFormat.speedValue(a.lifetimeAverageSpeed),
                unit: 'km/h',
                label: 'Average speed',
                metric: MetricId.lifetimeAverageSpeed,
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
            metric: MetricId.longestTrip,
            source: MetricSource.calculated,
          ),
          VehicleStat(
            // A dash rather than a zero when no trip recorded a speed.
            value: a.topSpeed == null
                ? TripDetailFormat.unavailable
                : TripDetailFormat.speedValue(a.topSpeed!),
            unit: a.topSpeed == null ? null : 'km/h',
            label: 'Top speed',
            metric: MetricId.vehicleTopSpeed,
            source: MetricSource.recorded,
          ),
          VehicleStat(
            value: a.highestElevation == null
                ? TripDetailFormat.unavailable
                : TripDetailFormat.metres(a.highestElevation!),
            unit: a.highestElevation == null ? null : 'm',
            label: 'Highest elevation',
            metric: MetricId.vehicleHighestElevation,
            source: MetricSource.recorded,
          ),
        ],
      ),
    );
  }

  Widget _buildFuelAndEfficiency(VehicleAnalysis a) {
    final v = _vehicle;
    final economy = v.displayFuelEconomy;
    final measured = Vehicle.convertEconomyFromStorage(
      _measuredEconomy,
      v.fuelEconomyUnit,
    );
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

    if (economy == null && measured == null) {
      return const DetailSection(
        title: 'Fuel & efficiency',
        child: DetailUnavailable(
          icon: Icons.local_gas_station_outlined,
          message:
              'Fuel economy not configured. Add one in Edit to see estimated '
              'consumption and cost, or log two full-tank fill-ups to measure it.',
        ),
      );
    }

    return DetailSection(
      title: 'Fuel & efficiency',
      subtitle: measured == null
          ? 'Consumption and cost use your configured economy'
          : 'Measured economy uses the latest complete tank interval',
      child: VehicleStatGrid(
        stats: [
          if (measured != null)
            VehicleStat(
              value: measured.toStringAsFixed(1),
              unit: v.fuelEconomyUnit.label,
              label: 'Measured economy',
              source: MetricSource.recorded,
            ),
          if (economy != null)
            VehicleStat(
              value: economy.toStringAsFixed(1),
              unit: v.fuelEconomyUnit.label,
              label: 'Configured economy',
              metric: MetricId.configuredEconomy,
            ),
          if (v.tankCapacity != null)
            VehicleStat(
              value: TripDetailFormat.metres(v.tankCapacity!, decimals: 0),
              unit: 'L',
              label: 'Tank capacity',
              metric: MetricId.tankCapacity,
            ),
          if (a.lifetimeFuelLitres != null)
            VehicleStat(
              value: TripDetailFormat.litres(a.lifetimeFuelLitres!),
              unit: 'L',
              label: 'Fuel consumed',
              metric: MetricId.estimatedFuelConsumed,
              source: MetricSource.estimated,
            ),
          if (a.lifetimeFuelCost != null)
            VehicleStat(
              value: TripDetailFormat.currency(a.lifetimeFuelCost!),
              label: 'Fuel cost',
              metric: MetricId.estimatedFuelCost,
              source: MetricSource.estimated,
            ),
        ],
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────
  // Fuel log
  // ───────────────────────────────────────────────────────────────

  Future<void> _addFuel() async {
    final saved = await showAddFuelSheet(
      context,
      vehicle: _vehicle,
      odometerFloor: _odometerFloor,
    );
    if (saved != true || !mounted) return;

    _changed = true;
    await _load();
  }

  Widget _buildFuelLog() {
    final colors = AppColors.of(context);

    return DetailSection(
      title: 'Fuel log',
      subtitle: 'Recorded fill-ups',
      trailing: SpringIconButton(
        icon: const Icon(Icons.add_rounded),
        iconSize: AppSpacing.iconSm,
        tooltip: 'Add fuel',
        semanticLabel: 'Add a fuel fill-up',
        showBackground: false,
        hapticType: HapticType.lightImpact,
        onPressed: _addFuel,
      ),
      child: _fuelEntries.isEmpty
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const DetailUnavailable(
                  icon: Icons.local_gas_station_outlined,
                  message:
                      'No fill-ups recorded yet. Add one to start building '
                      'real fuel history.',
                ),
                const SizedBox(height: AppSpacing.buttonCardGap),
                SpringButton(
                  onPressed: _addFuel,
                  label: 'Add Fuel',
                  variant: SpringButtonVariant.secondary,
                  leadingIcon: const Icon(Icons.add_rounded),
                  fullWidth: true,
                  hapticType: HapticType.lightImpact,
                ),
              ],
            )
          : Column(
              children: [
                for (var i = 0; i < _fuelEntries.length; i++) ...[
                  if (i > 0) const DetailDivider(),
                  _FuelRow(entry: _fuelEntries[i], colors: colors),
                ],
              ],
            ),
    );
  }

  // ───────────────────────────────────────────────────────────────
  // Odometer
  // ───────────────────────────────────────────────────────────────

  Future<void> _correctOdometer() async {
    final id = _vehicle.id;
    final current = _vehicle.odometer;
    if (id == null || current == null) return;
    final form = GlobalKey<FormState>();
    var value = '';
    double? parse(String input) =>
        double.tryParse(input.trim().replaceAll(',', '.'));
    final reading = await showDialog<double>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Correct Odometer'),
        scrollable: true,
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'A correction is added to the history. Measured economy will use fill-ups logged after it.',
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Correct reading',
                  suffixText: 'km',
                ),
                onChanged: (text) => value = text,
                validator: (text) {
                  final number = parse(text ?? '');
                  return number == null || !number.isFinite || number < 0
                      ? 'Enter a valid odometer reading.'
                      : null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(dialogContext, parse(value));
              }
            },
            child: const Text('Save Correction'),
          ),
        ],
      ),
    );
    if (!mounted || reading == null || reading == current) return;
    try {
      final result = await FuelService.instance.correctOdometer(id, reading);
      if (!mounted) return;
      if (!result.isSuccess) throw StateError(result.error!.message);
      _changed = true;
      await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save the correction. Try again.'),
          ),
        );
      }
    }
  }

  Widget _buildOdometer() {
    final current = _vehicle.odometer;
    final colors = AppColors.of(context);

    return DetailSection(
      title: 'Odometer',
      trailing: current == null || _vehicle.id == null
          ? null
          : SpringIconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'Correct odometer',
              onPressed: _correctOdometer,
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (current == null)
            const DetailUnavailable(
              message:
                  'No reading yet. It is set when you edit the vehicle or log '
                  'a fill-up.',
            )
          else
            VehicleHeroStat(
              stat: VehicleStat(
                value: TripDetailFormat.metres(current, decimals: 0),
                unit: 'km',
                label: 'Current',
                metric: MetricId.odometerReading,
                source: MetricSource.recorded,
              ),
            ),
          if (_odometerReadings.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            const DetailDivider(),
            const SizedBox(height: AppSpacing.tight),
            Text(
              'HISTORY',
              style: AppTypography.overline.copyWith(
                color: colors.textTertiary,
              ),
            ),
            for (final reading in _odometerReadings)
              _OdometerRow(reading: reading, colors: colors),
          ],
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
          metric: MetricId.configuredFuelPrice,
          value: TripDetailFormat.currency(v.fuelPricePerLitre!),
          unit: 'per L',
        ),
      if (v.odometer != null)
        DetailMetricRow(
          label: 'Odometer',
          metric: MetricId.odometerReading,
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

/// One recorded fill-up.
class _FuelRow extends StatelessWidget {
  const _FuelRow({required this.entry, required this.colors});

  final FuelEntry entry;
  final AppColorsData colors;

  @override
  Widget build(BuildContext context) {
    final total = entry.effectiveTotalCost;

    return Semantics(
      label:
          '${TripDetailFormat.fullDate(entry.recordedAt)}, '
          '${entry.litres.toStringAsFixed(1)} litres at '
          '${entry.odometer.toStringAsFixed(0)} kilometres'
          '${entry.isFullTank ? ', full tank' : ''}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.tight),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          TripDetailFormat.fullDate(entry.recordedAt),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.labelLarge.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      if (entry.isFullTank) ...[
                        const SizedBox(width: AppSpacing.tight),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: colors.successSoft,
                            borderRadius: AppRadii.xsBR,
                          ),
                          child: Text(
                            'FULL',
                            style: AppTypography.labelSmall.copyWith(
                              color: colors.success,
                              fontSize: 9,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${TripDetailFormat.metres(entry.odometer, decimals: 0)} km',
                    style: AppTypography.bodySmall.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.buttonCardGap),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${entry.litres.toStringAsFixed(1)} L',
                  style: AppTypography.monoMedium.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
                if (total != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    total.toStringAsFixed(2),
                    style: AppTypography.bodySmall.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One odometer history row, tagged with where the reading came from.
class _OdometerRow extends StatelessWidget {
  const _OdometerRow({required this.reading, required this.colors});

  final OdometerReading reading;
  final AppColorsData colors;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label:
          '${TripDetailFormat.fullDate(reading.recordedAt)}, '
          '${reading.reading.toStringAsFixed(0)} kilometres, '
          '${reading.source.label}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.tight),
        child: Row(
          children: [
            Expanded(
              child: Text(
                TripDetailFormat.fullDate(reading.recordedAt),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.bodyMedium.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.tight),
            Text(
              '${TripDetailFormat.metres(reading.reading, decimals: 0)} km',
              style: AppTypography.monoMedium.copyWith(
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(width: AppSpacing.tight),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: colors.brandSoft,
                borderRadius: AppRadii.xsBR,
              ),
              child: Text(
                reading.source.label.toUpperCase(),
                style: AppTypography.labelSmall.copyWith(
                  color: colors.brand,
                  fontSize: 9,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
