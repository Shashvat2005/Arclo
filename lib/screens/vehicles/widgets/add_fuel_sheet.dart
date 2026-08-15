import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/services/vehicle/fuel_service.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Records a refuelling event.
///
/// Returns true when an entry was saved. Validation lives in [FuelService];
/// this sheet only collects input and reports what the service rejected.
Future<bool?> showAddFuelSheet(
  BuildContext context, {
  required Vehicle vehicle,
  double? odometerFloor,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (_) => _AddFuelSheet(
      vehicle: vehicle,
      odometerFloor: odometerFloor,
    ),
  );
}

class _AddFuelSheet extends StatefulWidget {
  const _AddFuelSheet({required this.vehicle, this.odometerFloor});

  final Vehicle vehicle;

  /// Lowest odometer the entry may use; shown as guidance under the field.
  final double? odometerFloor;

  @override
  State<_AddFuelSheet> createState() => _AddFuelSheetState();
}

class _AddFuelSheetState extends State<_AddFuelSheet> {
  final _odometer = TextEditingController();
  final _litres = TextEditingController();
  final _price = TextEditingController();

  late DateTime _when = DateTime.now();
  bool _isFullTank = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();

    // Seed the price from the vehicle so the common case needs no typing.
    final price = widget.vehicle.fuelPricePerLitre;
    if (price != null && price > 0) {
      _price.text = price == price.roundToDouble()
          ? price.toStringAsFixed(0)
          : price.toStringAsFixed(2);
    }

    // Recompute the derived total as the inputs change.
    _litres.addListener(_onInputChanged);
    _price.addListener(_onInputChanged);
  }

  void _onInputChanged() => setState(() {});

  @override
  void dispose() {
    _litres.removeListener(_onInputChanged);
    _price.removeListener(_onInputChanged);
    _odometer.dispose();
    _litres.dispose();
    _price.dispose();
    super.dispose();
  }

  double? get _parsedLitres =>
      VehicleService.parsePositive(_litres.text);

  double? get _parsedPrice {
    final text = _price.text.trim();
    if (text.isEmpty) return null;
    final value = double.tryParse(text.replaceAll(',', '.'));
    return (value != null && value.isFinite && value >= 0) ? value : null;
  }

  /// Total is always derived, never a third editable field, so the three
  /// numbers can never disagree.
  double? get _total =>
      FuelService.computeTotalCost(_parsedLitres ?? 0, _parsedPrice);

  Future<void> _pickDateTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _when,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (date == null || !mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_when),
    );
    if (!mounted) return;

    setState(() {
      _when = DateTime(
        date.year,
        date.month,
        date.day,
        time?.hour ?? _when.hour,
        time?.minute ?? _when.minute,
      );
    });
  }

  Future<void> _save() async {
    final vehicleId = widget.vehicle.id;
    if (vehicleId == null || _saving) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    final result = await FuelService.instance.addFuelEntry(
      vehicleId: vehicleId,
      recordedAt: _when,
      odometer: VehicleService.parsePositive(_odometer.text) ?? -1,
      litres: _parsedLitres ?? 0,
      pricePerLitre: _parsedPrice,
      isFullTank: _isFullTank,
    );

    if (!mounted) return;

    if (!result.isSuccess) {
      setState(() {
        _saving = false;
        _error = result.error!.message;
      });
      return;
    }

    triggerHaptic(HapticType.success);
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final floor = widget.odometerFloor;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: TranslucentSurface(
        material: TranslucentMaterial.thick,
        borderRadius: AppRadii.sheetBR,
        child: Container(
          color: colors.surfaceOverlay.withValues(alpha: 0.92),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(
                      top: AppSpacing.buttonCardGap,
                    ),
                    decoration: BoxDecoration(
                      color: colors.borderStrong,
                      borderRadius: BorderRadius.circular(
                        AppRadii.sheetHandle,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.tight,
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              'Add Fuel',
                              style: AppTypography.headlineMedium.copyWith(
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.vehicle.name,
                            style: AppTypography.bodySmall.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  _Field(
                    label: 'Date',
                    child: _DateButton(
                      value: _when,
                      onTap: _pickDateTime,
                    ),
                  ),
                  _Field(
                    label: 'Odometer',
                    suffix: 'km',
                    controller: _odometer,
                    hint: floor == null
                        ? '43102'
                        : floor.toStringAsFixed(0),
                    helper: floor == null
                        ? null
                        : 'Must be at least ${floor.toStringAsFixed(0)} km',
                  ),
                  _Field(
                    label: 'Fuel added',
                    suffix: 'L',
                    controller: _litres,
                    hint: '42.3',
                  ),
                  _Field(
                    label: 'Price per litre',
                    controller: _price,
                    hint: '3.05',
                  ),
                  _TotalRow(total: _total),
                  _FullTankRow(
                    value: _isFullTank,
                    onChanged: (value) {
                      triggerHaptic(HapticType.selectionClick);
                      setState(() => _isFullTank = value);
                    },
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.tight,
                        AppSpacing.lg,
                        0,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            size: AppSpacing.iconSm,
                            color: colors.error,
                          ),
                          const SizedBox(width: AppSpacing.tight),
                          Expanded(
                            child: Text(
                              _error!,
                              style: AppTypography.bodySmall.copyWith(
                                color: colors.error,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.md,
                    ),
                    child: _Actions(
                      onCancel: () => Navigator.pop(context),
                      onSave: _save,
                      saving: _saving,
                    ),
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

/// Cancel and Save.
///
/// Side by side normally; stacked once text is scaled up, because two buttons
/// sharing a row cannot fit their labels at large sizes.
class _Actions extends StatelessWidget {
  const _Actions({
    required this.onCancel,
    required this.onSave,
    required this.saving,
  });

  final VoidCallback onCancel;
  final VoidCallback onSave;
  final bool saving;

  @override
  Widget build(BuildContext context) {
    final stacked = MediaQuery.textScalerOf(context).scale(1) >= 1.3;

    final cancel = SpringButton(
      onPressed: onCancel,
      label: 'Cancel',
      variant: SpringButtonVariant.secondary,
      fullWidth: true,
    );
    final save = SpringButton(
      onPressed: onSave,
      label: 'Save',
      enabled: !saving,
      fullWidth: true,
      hapticType: HapticType.mediumImpact,
    );

    if (stacked) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          save,
          const SizedBox(height: AppSpacing.tight),
          cancel,
        ],
      );
    }

    return Row(
      children: [
        Expanded(child: cancel),
        const SizedBox(width: AppSpacing.buttonCardGap),
        Expanded(child: save),
      ],
    );
  }
}

/// Labelled input row matching the vehicle editor: leading-aligned text,
/// comfortable height, one shared padding.
class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    this.controller,
    this.hint,
    this.suffix,
    this.helper,
    this.child,
  });

  final String label;
  final TextEditingController? controller;
  final String? hint;
  final String? suffix;
  final String? helper;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final stacked = MediaQuery.textScalerOf(context).scale(1) >= 1.3;

    final input =
        child ??
        TextField(
          controller: controller,
          textAlign: TextAlign.start,
          textAlignVertical: TextAlignVertical.center,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
          ],
          style: AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
          decoration: InputDecoration(
            isDense: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: true,
            fillColor: colors.surfaceHover,
            hintText: hint,
            hintStyle: AppTypography.bodyMedium.copyWith(
              color: colors.textTertiary,
            ),
            suffixText: suffix,
            suffixStyle: AppTypography.labelSmall.copyWith(
              color: colors.textTertiary,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.buttonCardGap,
              vertical: AppSpacing.tight + 2,
            ),
            constraints: const BoxConstraints(minHeight: 44),
          ),
        );

    final decorated = ClipRRect(
      borderRadius: AppRadii.smBR,
      child: input,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.tight,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (stacked) ...[
            Text(
              label,
              style: AppTypography.bodyMedium.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            decorated,
          ] else
            Row(
              children: [
                Expanded(
                  flex: 4,
                  child: Text(
                    label,
                    style: AppTypography.bodyMedium.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.tight),
                Expanded(flex: 6, child: decorated),
              ],
            ),
          if (helper != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              helper!,
              style: AppTypography.bodySmall.copyWith(
                color: colors.textTertiary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DateButton extends StatelessWidget {
  const _DateButton({required this.value, required this.onTap});

  final DateTime value;
  final VoidCallback onTap;

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  String get _label {
    final hour = value.hour % 12 == 0 ? 12 : value.hour % 12;
    final minute = value.minute.toString().padLeft(2, '0');
    final period = value.hour >= 12 ? 'PM' : 'AM';
    return '${_months[value.month - 1]} ${value.day}, ${value.year}  '
        '$hour:$minute $period';
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Semantics(
      button: true,
      label: 'Date and time: $_label',
      excludeSemantics: true,
      child: Material(
        color: colors.surfaceHover,
        borderRadius: AppRadii.smBR,
        child: InkWell(
          borderRadius: AppRadii.smBR,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.buttonCardGap,
              vertical: AppSpacing.tight,
            ),
            child: Text(
              _label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodyMedium.copyWith(
                color: colors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Read-only derived total, so litres and price stay the only editable inputs.
class _TotalRow extends StatelessWidget {
  const _TotalRow({required this.total});

  final double? total;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.tight,
        AppSpacing.lg,
        AppSpacing.tight,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Total cost',
              style: AppTypography.bodyMedium.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
          Flexible(
            child: Text(
              total == null ? '—' : total!.toStringAsFixed(2),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: AppTypography.monoMedium.copyWith(
                color: total == null ? colors.textTertiary : colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FullTankRow extends StatelessWidget {
  const _FullTankRow({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Full tank',
                  style: AppTypography.bodyMedium.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Needed to measure real economy later',
                  style: AppTypography.bodySmall.copyWith(
                    color: colors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: value,
            onChanged: onChanged,
            activeTrackColor: colors.brand,
          ),
        ],
      ),
    );
  }
}
