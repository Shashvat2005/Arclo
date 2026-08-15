import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter/material.dart';

/// Vehicle picker shown before recording starts.
///
/// Returns the chosen vehicle, or null when the user cancels. A null result
/// means "do not start a trip"; the caller already treats it that way.
///
/// Presented as a sheet rather than an AlertDialog so it matches the other
/// pickers in the app and always has an obvious way out.
Future<Vehicle?> showVehicleSelector(
  BuildContext context, {
  required List<Vehicle> vehicles,
  Vehicle? initialSelection,
}) {
  return showModalBottomSheet<Vehicle>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    // Tapping outside cancels, same as the Cancel button.
    isDismissible: true,
    enableDrag: true,
    builder: (sheetContext) => _VehicleSelector(
      vehicles: vehicles,
      initialSelection: initialSelection,
    ),
  );
}

class _VehicleSelector extends StatefulWidget {
  const _VehicleSelector({required this.vehicles, this.initialSelection});

  final List<Vehicle> vehicles;
  final Vehicle? initialSelection;

  @override
  State<_VehicleSelector> createState() => _VehicleSelectorState();
}

class _VehicleSelectorState extends State<_VehicleSelector> {
  late List<Vehicle> _vehicles = List.of(widget.vehicles);
  int? _selectedId;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Start on the default (or the caller's suggestion) so the common case is
    // one tap on Start, not a fresh choice every time.
    _selectedId =
        widget.initialSelection?.id ??
        _vehicles.where((v) => v.isDefault).firstOrNull?.id ??
        (_vehicles.length == 1 ? _vehicles.first.id : null);
  }

  Vehicle? get _selected =>
      _vehicles.where((v) => v.id == _selectedId).firstOrNull;

  Future<void> _addVehicle() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _QuickAddVehicleDialog(),
    );
    if (name == null || !mounted) return;

    setState(() => _busy = true);

    final service = VehicleService.instance;
    final id = await service.createVehicle(Vehicle(name: name));
    final refreshed = await service.getVehicles();

    if (!mounted) return;
    setState(() {
      _vehicles = refreshed;
      if (id != null) _selectedId = id;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final selected = _selected;

    return TranslucentSurface(
      material: TranslucentMaterial.thick,
      borderRadius: AppRadii.sheetBR,
      child: Container(
        color: colors.surfaceOverlay.withValues(alpha: 0.92),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(top: AppSpacing.buttonCardGap),
                decoration: BoxDecoration(
                  color: colors.borderStrong,
                  borderRadius: BorderRadius.circular(AppRadii.sheetHandle),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.md,
                  AppSpacing.lg,
                  AppSpacing.tight,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              'Select Vehicle',
                              style: AppTypography.headlineMedium.copyWith(
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Which vehicle are you driving?',
                            style: AppTypography.bodySmall.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SpringIconButton(
                      icon: const Icon(Icons.add_rounded),
                      tooltip: 'Add vehicle',
                      semanticLabel: 'Add a new vehicle',
                      hapticType: HapticType.lightImpact,
                      onPressed: _busy ? null : _addVehicle,
                    ),
                  ],
                ),
              ),
              Flexible(
                child: _vehicles.isEmpty
                    ? _EmptyVehicles(onAdd: _busy ? null : _addVehicle)
                    : ListView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.only(bottom: AppSpacing.tight),
                        itemCount: _vehicles.length,
                        itemBuilder: (context, index) {
                          final vehicle = _vehicles[index];
                          return _VehicleRow(
                            vehicle: vehicle,
                            isSelected: vehicle.id == _selectedId,
                            onTap: () {
                              triggerHaptic(HapticType.selectionClick);
                              setState(() => _selectedId = vehicle.id);
                            },
                          );
                        },
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.tight,
                  AppSpacing.lg,
                  AppSpacing.md,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: SpringButton(
                        // Cancel is always present. Returning null tells Home
                        // not to start anything.
                        onPressed: () => Navigator.pop(context),
                        label: 'Cancel',
                        variant: SpringButtonVariant.secondary,
                        fullWidth: true,
                        semanticLabel: 'Cancel and do not start a trip',
                      ),
                    ),
                    const SizedBox(width: AppSpacing.buttonCardGap),
                    Expanded(
                      child: SpringButton(
                        onPressed: selected == null
                            ? null
                            : () => Navigator.pop(context, selected),
                        label: 'Start',
                        enabled: selected != null && !_busy,
                        fullWidth: true,
                        semanticLabel: selected == null
                            ? 'Select a vehicle to start'
                            : 'Start trip with ${selected.name}',
                        hapticType: HapticType.mediumImpact,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One selectable vehicle, showing what distinguishes it from the others.
class _VehicleRow extends StatelessWidget {
  const _VehicleRow({
    required this.vehicle,
    required this.isSelected,
    required this.onTap,
  });

  final Vehicle vehicle;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    final economy = vehicle.displayFuelEconomy;
    final details = <String>[
      if (vehicle.hasDescriptor) vehicle.descriptor,
      if (economy != null)
        '${economy.toStringAsFixed(1)} ${vehicle.fuelEconomyUnit.label}',
    ];

    return Semantics(
      button: true,
      selected: isSelected,
      inMutuallyExclusiveGroup: true,
      label: vehicle.isDefault ? '${vehicle.name}, default' : vehicle.name,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.buttonCardGap,
              ),
              child: Row(
                children: [
                  Container(
                    width: AppSpacing.avatarMd,
                    height: AppSpacing.avatarMd,
                    decoration: BoxDecoration(
                      color: isSelected ? colors.brand : colors.brandSoft,
                      borderRadius: AppRadii.mdBR,
                    ),
                    child: Icon(
                      Icons.directions_car_rounded,
                      size: AppSpacing.iconSm,
                      color: isSelected ? colors.textOnBrand : colors.brand,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.buttonCardGap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                vehicle.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.labelLarge.copyWith(
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                            if (vehicle.isDefault) ...[
                              const SizedBox(width: AppSpacing.tight),
                              const _DefaultBadge(),
                            ],
                          ],
                        ),
                        if (details.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            details.join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.bodySmall.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.tight),
                  Icon(
                    isSelected
                        ? Icons.check_circle_rounded
                        : Icons.circle_outlined,
                    color: isSelected ? colors.brand : colors.textTertiary,
                    size: AppSpacing.iconMd,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DefaultBadge extends StatelessWidget {
  const _DefaultBadge();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: colors.brandSoft,
        borderRadius: AppRadii.xsBR,
      ),
      child: Text(
        'DEFAULT',
        style: AppTypography.labelSmall.copyWith(
          color: colors.brand,
          fontSize: 9,
        ),
      ),
    );
  }
}

class _EmptyVehicles extends StatelessWidget {
  const _EmptyVehicles({required this.onAdd});

  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.tight,
        AppSpacing.lg,
        AppSpacing.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.directions_car_outlined,
            size: AppSpacing.iconXxl,
            color: colors.textTertiary,
          ),
          const SizedBox(height: AppSpacing.buttonCardGap),
          Text(
            'No vehicles yet',
            style: AppTypography.headlineSmall.copyWith(
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.tight),
          Text(
            'Add the vehicle you are driving to start recording.',
            textAlign: TextAlign.center,
            style: AppTypography.bodySmall.copyWith(
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          SpringButton(
            onPressed: onAdd,
            label: 'Add Vehicle',
            leadingIcon: const Icon(Icons.add_rounded),
            hapticType: HapticType.lightImpact,
          ),
        ],
      ),
    );
  }
}

/// Name-only prompt, so starting a trip is never blocked by the full editor.
/// The rest of the profile is filled in later from Settings.
class _QuickAddVehicleDialog extends StatefulWidget {
  const _QuickAddVehicleDialog();

  @override
  State<_QuickAddVehicleDialog> createState() => _QuickAddVehicleDialogState();
}

class _QuickAddVehicleDialogState extends State<_QuickAddVehicleDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.dialogBR),
      backgroundColor: colors.surfaceElevated,
      title: Text(
        'Add Vehicle',
        style: AppTypography.headlineSmall.copyWith(color: colors.textPrimary),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        style: AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
        decoration: InputDecoration(
          labelText: 'Vehicle Name',
          labelStyle: AppTypography.bodySmall.copyWith(
            color: colors.textSecondary,
          ),
          hintText: 'e.g., Toyota Camry',
          hintStyle: AppTypography.bodyMedium.copyWith(
            color: colors.textTertiary,
          ),
          filled: true,
          fillColor: colors.surfaceHover,
          border: const OutlineInputBorder(
            borderRadius: AppRadii.inputBR,
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: AppRadii.inputBR,
            borderSide: BorderSide(color: colors.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: AppRadii.inputBR,
            borderSide: BorderSide(color: colors.brand, width: 1.5),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'Cancel',
            style: AppTypography.labelLarge.copyWith(color: colors.textPrimary),
          ),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _controller,
          builder: (context, value, _) => FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.brand,
              foregroundColor: colors.textOnBrand,
              shape: const RoundedRectangleBorder(
                borderRadius: AppRadii.buttonBR,
              ),
            ),
            onPressed: value.text.trim().isEmpty ? null : _submit,
            child: Text('Add', style: AppTypography.labelLarge),
          ),
        ),
      ],
    );
  }
}
