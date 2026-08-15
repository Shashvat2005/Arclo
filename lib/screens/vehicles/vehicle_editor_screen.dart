import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/shadows.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/services/vehicle/fuel_service.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Full vehicle profile editor.
///
/// Grouped sections matching the Settings language rather than one long form,
/// so each area can be scanned and skipped. Every field except the name is
/// optional; blank input clears the stored value.
class VehicleEditorScreen extends StatefulWidget {
  const VehicleEditorScreen({super.key, this.vehicle});

  /// Null creates a new vehicle.
  final Vehicle? vehicle;

  @override
  State<VehicleEditorScreen> createState() => _VehicleEditorScreenState();
}

class _VehicleEditorScreenState extends State<VehicleEditorScreen> {
  late final Map<String, TextEditingController> _fields;

  FuelType? _fuelType;
  Transmission? _transmission;
  DriveType? _driveType;
  late FuelEconomyUnit _economyUnit;
  late bool _isDefault;
  bool _saving = false;

  bool get _isEditing => widget.vehicle?.id != null;

  @override
  void initState() {
    super.initState();
    final v = widget.vehicle;

    _fields = {
      'name': TextEditingController(text: v?.name ?? ''),
      'make': TextEditingController(text: v?.make ?? ''),
      'model': TextEditingController(text: v?.model ?? ''),
      'variant': TextEditingController(text: v?.variant ?? ''),
      'year': TextEditingController(text: v?.modelYear?.toString() ?? ''),
      'registration': TextEditingController(text: v?.registration ?? ''),
      'color': TextEditingController(text: v?.color ?? ''),
      'economy': TextEditingController(text: _number(v?.displayFuelEconomy)),
      'tank': TextEditingController(text: _number(v?.tankCapacity)),
      'price': TextEditingController(text: _number(v?.fuelPricePerLitre)),
      'odometer': TextEditingController(text: _number(v?.odometer)),
    };

    _fuelType = v?.fuelType;
    _transmission = v?.transmission;
    _driveType = v?.driveType;
    _economyUnit = v?.fuelEconomyUnit ?? FuelEconomyUnit.litresPer100km;
    _isDefault = v?.isDefault ?? false;
  }

  static String _number(double? value) {
    if (value == null || !value.isFinite) return '';
    return value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(2);
  }

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String? _text(String key) =>
      VehicleService.normalizeText(_fields[key]!.text);

  Future<void> _save() async {
    final name = _text('name');
    if (name == null || _saving) return;

    setState(() => _saving = true);

    // Economy is entered in the chosen unit and stored as L/100 km, so the
    // stored meaning never depends on what the user was looking at.
    final economy = Vehicle.convertEconomyToStorage(
      VehicleService.parsePositive(_fields['economy']!.text),
      _economyUnit,
    );

    final base = widget.vehicle ?? Vehicle(name: name);
    final updated = Vehicle(
      id: base.id,
      name: name,
      make: _text('make'),
      model: _text('model'),
      variant: _text('variant'),
      modelYear: VehicleService.parseYear(_fields['year']!.text),
      registration: _text('registration'),
      color: _text('color'),
      fuelType: _fuelType,
      transmission: _transmission,
      driveType: _driveType,
      fuelEconomy: economy,
      fuelEconomyUnit: _economyUnit,
      tankCapacity: VehicleService.parsePositive(_fields['tank']!.text),
      fuelPricePerLitre: VehicleService.parsePositive(_fields['price']!.text),
      odometer: VehicleService.parsePositive(_fields['odometer']!.text),
      isDefault: _isDefault,
    );

    final service = VehicleService.instance;
    final fuel = FuelService.instance;

    // The odometer is written through FuelService so the change lands in the
    // append-only history as a manual reading, rather than silently
    // overwriting the vehicle's current value.
    final enteredOdometer = VehicleService.parsePositive(
      _fields['odometer']!.text,
    );
    final odometerChanged =
        enteredOdometer != null && enteredOdometer != widget.vehicle?.odometer;

    // Check the reading before writing anything. Clearing the column first and
    // validating afterwards would lose the stored odometer on rejection.
    if (odometerChanged && base.id != null) {
      final floor = await fuel.currentOdometerFloor(base.id!);
      if (floor != null && enteredOdometer < floor) {
        if (!mounted) return;
        setState(() => _saving = false);
        _showError(FuelValidationError.odometerBelowCurrent.message);
        return;
      }
    }

    final int? savedId;
    if (_isEditing) {
      // Hand the odometer column to FuelService when it changed, so the value
      // and its history row are written together.
      final ok = await service.updateVehicle(
        odometerChanged ? updated.copyWith(clearOdometer: true) : updated,
      );
      savedId = ok ? base.id : null;
    } else {
      savedId = await service.createVehicle(updated);
    }

    final ok = savedId != null;

    if (ok && odometerChanged) {
      final result = await fuel.addManualOdometerReading(
        vehicleId: savedId,
        reading: enteredOdometer,
      );

      if (!result.isSuccess && mounted) {
        setState(() => _saving = false);
        _showError(result.error!.message);
        return;
      }
    }

    if (!mounted) return;

    if (!ok) {
      setState(() => _saving = false);
      _showError('Could not save vehicle');
      return;
    }

    triggerHaptic(HapticType.success);
    Navigator.of(context).pop(true);
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: AppTypography.bodyMedium),
        behavior: SnackBarBehavior.floating,
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.buttonBR),
        margin: const EdgeInsets.all(AppSpacing.md),
      ),
    );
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
            _EditorHeader(
              title: _isEditing ? 'Edit Vehicle' : 'New Vehicle',
              onClose: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
                children: [
                  _EditorSection(
                    title: 'Vehicle',
                    children: [
                      _TextRow(
                        label: 'Name',
                        hint: 'Required',
                        controller: _fields['name']!,
                        capitalize: true,
                        autofocus: !_isEditing,
                      ),
                      _TextRow(
                        label: 'Make',
                        hint: 'Toyota',
                        controller: _fields['make']!,
                        capitalize: true,
                      ),
                      _TextRow(
                        label: 'Model',
                        hint: 'Fortuner',
                        controller: _fields['model']!,
                        capitalize: true,
                      ),
                      _TextRow(
                        label: 'Variant',
                        hint: 'GR-S',
                        controller: _fields['variant']!,
                        capitalize: true,
                      ),
                      _TextRow(
                        label: 'Year',
                        hint: '2021',
                        controller: _fields['year']!,
                        numeric: true,
                        integer: true,
                      ),
                      _TextRow(
                        label: 'Registration',
                        hint: 'DXB A 12345',
                        controller: _fields['registration']!,
                        uppercase: true,
                      ),
                      _TextRow(
                        label: 'Color',
                        hint: 'Pearl White',
                        controller: _fields['color']!,
                        capitalize: true,
                      ),
                    ],
                  ),
                  _EditorSection(
                    title: 'Specifications',
                    children: [
                      _ChoiceRow<FuelType>(
                        label: 'Fuel type',
                        values: FuelType.values,
                        selected: _fuelType,
                        labelOf: (v) => v.label,
                        onChanged: (v) => setState(() => _fuelType = v),
                      ),
                      _ChoiceRow<Transmission>(
                        label: 'Transmission',
                        values: Transmission.values,
                        selected: _transmission,
                        labelOf: (v) => v.label,
                        onChanged: (v) => setState(() => _transmission = v),
                      ),
                      _ChoiceRow<DriveType>(
                        label: 'Drive type',
                        values: DriveType.values,
                        selected: _driveType,
                        labelOf: (v) => v.label,
                        onChanged: (v) => setState(() => _driveType = v),
                      ),
                    ],
                  ),
                  _EditorSection(
                    title: 'Fuel & Efficiency',
                    footer:
                        'Used only to estimate fuel use. Estimates are always '
                        'labelled EST and never shown as measured.',
                    children: [
                      _ChoiceRow<FuelEconomyUnit>(
                        label: 'Economy unit',
                        values: FuelEconomyUnit.values,
                        selected: _economyUnit,
                        labelOf: (v) => v.label,
                        allowNone: false,
                        onChanged: (v) => setState(
                          () => _economyUnit = v ?? _economyUnit,
                        ),
                      ),
                      _TextRow(
                        label: 'Fuel economy',
                        hint: _economyUnit == FuelEconomyUnit.litresPer100km
                            ? '7.5'
                            : '13.3',
                        suffix: _economyUnit.label,
                        controller: _fields['economy']!,
                        numeric: true,
                      ),
                      _TextRow(
                        label: 'Tank capacity',
                        hint: '55',
                        suffix: 'L',
                        controller: _fields['tank']!,
                        numeric: true,
                      ),
                      _TextRow(
                        label: 'Fuel price',
                        hint: '3.05',
                        suffix: 'per L',
                        controller: _fields['price']!,
                        numeric: true,
                      ),
                    ],
                  ),
                  _EditorSection(
                    title: 'Odometer',
                    footer:
                        'Context only. Trip distances always come from GPS.',
                    children: [
                      _TextRow(
                        label: 'Current reading',
                        hint: '48200',
                        suffix: 'km',
                        controller: _fields['odometer']!,
                        numeric: true,
                      ),
                    ],
                  ),
                  _EditorSection(
                    title: 'Preferences',
                    footer:
                        'The default vehicle is pre-selected when you start a '
                        'trip. Only one vehicle can be the default.',
                    children: [
                      _SwitchRow(
                        label: 'Default vehicle',
                        value: _isDefault,
                        onChanged: (value) {
                          triggerHaptic(HapticType.selectionClick);
                          setState(() => _isDefault = value);
                        },
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.md,
                      0,
                    ),
                    child: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _fields['name']!,
                      builder: (context, value, _) => SpringButton(
                        onPressed: _save,
                        label: 'Save Vehicle',
                        enabled: value.text.trim().isNotEmpty && !_saving,
                        fullWidth: true,
                        hapticType: HapticType.mediumImpact,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditorHeader extends StatelessWidget {
  const _EditorHeader({required this.title, required this.onClose});

  final String title;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.tight,
        AppSpacing.tight,
        AppSpacing.md,
        AppSpacing.tight,
      ),
      child: Row(
        children: [
          SpringIconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded),
            iconSize: AppSpacing.iconSm,
            tooltip: 'Back',
            semanticLabel: 'Close vehicle editor',
            showBackground: false,
            hapticType: HapticType.lightImpact,
            onPressed: onClose,
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: AppTypography.headlineLarge.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Grouped card matching the Settings sections.
class _EditorSection extends StatelessWidget {
  const _EditorSection({
    required this.title,
    required this.children,
    this.footer,
  });

  final String title;
  final List<Widget> children;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.md,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(
              left: AppSpacing.xs,
              bottom: AppSpacing.tight,
            ),
            child: Semantics(
              header: true,
              child: Text(
                title.toUpperCase(),
                style: AppTypography.overline.copyWith(
                  color: colors.textTertiary,
                ),
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: colors.surfaceBase,
              borderRadius: AppRadii.cardBR,
              border: Border.all(color: colors.border),
              boxShadow: AppShadows.level1,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0)
                    Divider(height: 1, thickness: 1, color: colors.border),
                  children[i],
                ],
              ],
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.only(
                left: AppSpacing.xs,
                top: AppSpacing.tight,
              ),
              child: Text(
                footer!,
                style: AppTypography.bodySmall.copyWith(
                  color: colors.textTertiary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One labelled input row.
///
/// The field is always leading-aligned so the caret starts where the text
/// does, and every field in a section shares the same leading edge. Above a
/// large text scale the label moves above the field so neither is squeezed.
class _TextRow extends StatelessWidget {
  const _TextRow({
    required this.label,
    required this.hint,
    required this.controller,
    this.suffix,
    this.numeric = false,
    this.integer = false,
    this.capitalize = false,
    this.uppercase = false,
    this.autofocus = false,
  });

  /// Comfortable iOS-form row height. A minimum, not a fixed height, so the
  /// row grows with text scale instead of clipping.
  static const double minRowHeight = 52;

  final String label;
  final String hint;
  final TextEditingController controller;
  final String? suffix;
  final bool numeric;
  final bool integer;
  final bool capitalize;
  final bool uppercase;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.3;

    final field = TextField(
      controller: controller,
      autofocus: autofocus,
      // Leading alignment in both layouts: the caret belongs at the start of
      // the field, not floating against its right edge.
      textAlign: TextAlign.start,
      textAlignVertical: TextAlignVertical.center,
      keyboardType: numeric
          ? (integer
                ? TextInputType.number
                : const TextInputType.numberWithOptions(decimal: true))
          : TextInputType.text,
      textCapitalization: capitalize
          ? TextCapitalization.words
          : TextCapitalization.none,
      inputFormatters: [
        if (integer) FilteringTextInputFormatter.digitsOnly,
        if (numeric && !integer)
          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
        if (uppercase) _UpperCaseFormatter(),
      ],
      style: AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
      decoration: InputDecoration(
        // isDense with zero padding collapsed these to a single text line.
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
        // Same padding for every field, so hints and values line up down the
        // whole section.
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.buttonCardGap,
          vertical: AppSpacing.tight + 2,
        ),
        constraints: const BoxConstraints(minHeight: minRowHeight - 8),
      ),
    );

    final decorated = ClipRRect(
      borderRadius: AppRadii.smBR,
      child: field,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.tight,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: minRowHeight),
        child: stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: AppTypography.bodyMedium.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  decorated,
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.center,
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
      ),
    );
  }
}

class _UpperCaseFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}

/// Row that opens a picker of enum options, with a "Not set" escape.
class _ChoiceRow<T> extends StatelessWidget {
  const _ChoiceRow({
    required this.label,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
    this.allowNone = true,
  });

  final String label;
  final List<T> values;
  final T? selected;
  final String Function(T value) labelOf;
  final ValueChanged<T?> onChanged;
  final bool allowNone;

  Future<void> _pick(BuildContext context) async {
    final colors = AppColors.of(context);

    final result = await showModalBottomSheet<Object?>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (sheetContext) => TranslucentSurface(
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
                  margin: const EdgeInsets.only(
                    top: AppSpacing.buttonCardGap,
                    bottom: AppSpacing.tight,
                  ),
                  decoration: BoxDecoration(
                    color: colors.borderStrong,
                    borderRadius: BorderRadius.circular(AppRadii.sheetHandle),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.tight,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      label,
                      style: AppTypography.headlineSmall.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      if (allowNone)
                        _OptionTile(
                          label: 'Not set',
                          isSelected: selected == null,
                          onTap: () => Navigator.pop(sheetContext, _none),
                        ),
                      for (final value in values)
                        _OptionTile(
                          label: labelOf(value),
                          isSelected: value == selected,
                          onTap: () => Navigator.pop(sheetContext, value),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.tight),
              ],
            ),
          ),
        ),
      ),
    );

    if (result == null) return;
    onChanged(identical(result, _none) ? null : result as T);
  }

  /// Sentinel distinguishing "chose Not set" from "dismissed the sheet".
  static const Object _none = Object();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final value = selected;

    return Semantics(
      button: true,
      label: '$label: ${value == null ? 'Not set' : labelOf(value)}',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _pick(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.buttonCardGap,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: AppTypography.bodyMedium.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.tight),
                  Flexible(
                    child: Text(
                      value == null ? 'Not set' : labelOf(value),
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyMedium.copyWith(
                        color: value == null
                            ? colors.textTertiary
                            : colors.textPrimary,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: AppSpacing.iconMd,
                    color: colors.textTertiary,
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

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Semantics(
      button: true,
      selected: isSelected,
      inMutuallyExclusiveGroup: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.buttonCardGap,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: AppTypography.bodyMedium.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  if (isSelected)
                    Icon(
                      Icons.check_rounded,
                      color: colors.brand,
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

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.tight,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: AppTypography.bodyMedium.copyWith(
                color: colors.textPrimary,
              ),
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
