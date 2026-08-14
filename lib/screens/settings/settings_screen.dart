import 'package:car_tracker/database/dao/vehicle_dao.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/providers/theme_provider.dart';
import 'package:car_tracker/repository/vehicle_repository.dart';
import 'package:car_tracker/screens/settings/widgets/settings_section.dart';
import 'package:car_tracker/screens/settings/widgets/settings_tile.dart';
import 'package:car_tracker/screens/settings/widgets/theme_selector.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  /// Bottom padding so the last section clears the floating nav bar.
  static const double _listBottomInset =
      AppSpacing.navBarBottomInset + AppSpacing.navBarHeight + AppSpacing.lg;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final themeProvider = context.watch<ThemeProvider>();

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: _listBottomInset),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md + AppSpacing.xs,
                AppSpacing.lg,
                AppSpacing.md + AppSpacing.xs,
                0,
              ),
              child: Semantics(
                header: true,
                child: Text(
                  'Settings',
                  style: AppTypography.displayMedium.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ),
            SettingsSection(
              title: 'Appearance',
              children: [
                // Single child, so no divider splits the label from its control.
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SettingsTile(
                      icon: Icons.dark_mode_rounded,
                      title: 'Theme',
                      subtitle: 'Choose your preferred appearance',
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        0,
                        AppSpacing.md,
                        AppSpacing.md,
                      ),
                      child: ThemeSelector(
                        currentMode: themeProvider.themeMode,
                        onChanged: themeProvider.setThemeMode,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            SettingsSection(
              title: 'General',
              children: [
                SettingsTile(
                  icon: Icons.info_outline_rounded,
                  title: 'About',
                  subtitle: 'Version 1.0.0',
                  onTap: () => _showAboutDialog(context),
                ),
                SettingsTile(
                  icon: Icons.privacy_tip_outlined,
                  title: 'Privacy Policy',
                  subtitle: 'View our privacy policy',
                  onTap: () {},
                ),
                SettingsTile(
                  icon: Icons.description_outlined,
                  title: 'Terms of Service',
                  subtitle: 'View terms and conditions',
                  onTap: () {},
                ),
              ],
            ),
            const _VehiclesSection(),
            SettingsSection(
              title: 'Data',
              children: [
                SettingsTile(
                  icon: Icons.download_outlined,
                  title: 'Export Data',
                  subtitle: 'Export your trips as GPX/CSV',
                  onTap: () => _exportData(context),
                ),
                SettingsTile(
                  icon: Icons.delete_outline_rounded,
                  title: 'Clear All Trips',
                  subtitle: 'Permanently delete all trip history',
                  titleColor: colors.error,
                  iconColor: colors.error,
                  onTap: () => _showClearTripsDialog(context),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showAboutDialog(BuildContext context) {
    final colors = AppColors.of(context);

    showAboutDialog(
      context: context,
      applicationName: 'Car Tracker',
      applicationVersion: '1.0.0',
      applicationIcon: Icon(
        Icons.directions_car_filled_rounded,
        size: AppSpacing.xxl,
        color: colors.brand,
      ),
      children: [
        Text(
          'A simple and elegant app to track your drives.',
          style: AppTypography.bodyMedium.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          'Built with Flutter',
          style: AppTypography.bodySmall.copyWith(color: colors.textTertiary),
        ),
      ],
    );
  }

  void _showClearTripsDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (dialogContext) => SettingsDialogShell(
        title: 'Clear All Trips',
        message:
            'This will permanently delete all your trip history. This action cannot be undone.',
        confirmLabel: 'Delete',
        isDestructive: true,
        onConfirm: () {
          Navigator.pop(dialogContext);
          _clearAllTrips(context);
        },
      ),
    );
  }

  Future<void> _clearAllTrips(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    _showProgress(context);

    try {
      await TripService.instance.clearAllTrips();
      if (!context.mounted) return;
      Navigator.pop(context);
      _showSnackBar(messenger, 'All trips cleared successfully');
    } catch (e) {
      if (!context.mounted) return;
      Navigator.pop(context);
      _showSnackBar(messenger, 'Failed to clear trips: $e');
    }
  }

  Future<void> _exportData(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    _showProgress(context);

    try {
      final exportPath = await TripService.instance.exportAllTrips();
      if (!context.mounted) return;
      Navigator.pop(context);
      _showSnackBar(messenger, 'Data exported to: $exportPath');
    } catch (e) {
      if (!context.mounted) return;
      Navigator.pop(context);
      _showSnackBar(messenger, 'Failed to export data: $e');
    }
  }

  /// Blocking progress overlay. Uses the translucent material because it sits
  /// over the content it is acting on.
  void _showProgress(BuildContext context) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => Center(
        child: TranslucentSurface(
          material: TranslucentMaterial.thick,
          borderRadius: AppRadii.cardBR,
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: const SizedBox(
            width: AppSpacing.xl,
            height: AppSpacing.xl,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
        ),
      ),
    );
  }

  void _showSnackBar(ScaffoldMessengerState messenger, String message) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(message, style: AppTypography.bodyMedium),
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.buttonBR),
        margin: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.md,
          _listBottomInset,
        ),
      ),
    );
  }
}

/// Shared confirm dialog styling for Settings.
class SettingsDialogShell extends StatelessWidget {
  const SettingsDialogShell({
    super.key,
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.onConfirm,
    this.isDestructive = false,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final VoidCallback onConfirm;
  final bool isDestructive;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.dialogBR),
      backgroundColor: colors.surfaceElevated,
      title: Text(
        title,
        style: AppTypography.headlineSmall.copyWith(color: colors.textPrimary),
      ),
      content: Text(
        message,
        style: AppTypography.bodyMedium.copyWith(color: colors.textSecondary),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'Cancel',
            style: AppTypography.labelLarge.copyWith(color: colors.textPrimary),
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: isDestructive ? colors.error : colors.brand,
            foregroundColor: colors.textOnBrand,
            shape: const RoundedRectangleBorder(
              borderRadius: AppRadii.buttonBR,
            ),
          ),
          onPressed: onConfirm,
          child: Text(confirmLabel, style: AppTypography.labelLarge),
        ),
      ],
    );
  }
}

class _VehiclesSection extends StatefulWidget {
  const _VehiclesSection();

  @override
  State<_VehiclesSection> createState() => _VehiclesSectionState();
}

class _VehiclesSectionState extends State<_VehiclesSection> {
  List<Vehicle> _vehicles = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadVehicles();
  }

  Future<void> _loadVehicles() async {
    final repo = VehicleRepository(VehicleDao());
    final vehicles = await repo.getAllVehicles();
    if (mounted) {
      setState(() {
        _vehicles = vehicles;
        _loading = false;
      });
    }
  }

  /// The dialog only collects intent; all repository work happens here after it
  /// closes, so no BuildContext is held across an await.
  Future<void> _showVehicleDialog({Vehicle? vehicle}) async {
    final isEditing = vehicle != null;

    final result = await showDialog<_VehicleDialogResult>(
      context: context,
      builder: (_) => _VehicleDialog(vehicle: vehicle),
    );

    if (result == null) return;

    final repo = VehicleRepository(VehicleDao());

    switch (result.action) {
      case _VehicleAction.delete:
        final id = vehicle?.id;
        if (id != null) await repo.deleteVehicle(id);
      case _VehicleAction.save:
        if (isEditing) {
          await repo.updateVehicle(
            vehicle.copyWith(
              name: result.name,
              fuelEconomy: result.fuelEconomy,
              fuelPricePerLitre: result.fuelPrice,
              // Blank input clears the value rather than keeping the old one.
              clearFuelEconomy: result.fuelEconomy == null,
              clearFuelPrice: result.fuelPrice == null,
            ),
          );
        } else {
          await repo.addVehicle(
            Vehicle(
              name: result.name,
              fuelEconomy: result.fuelEconomy,
              fuelPricePerLitre: result.fuelPrice,
            ),
          );
        }
    }

    if (mounted) _loadVehicles();
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSection(
      title: 'Vehicles',
      children: [
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(AppSpacing.lg),
            child: Center(
              child: SizedBox(
                width: AppSpacing.lg,
                height: AppSpacing.lg,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            ),
          )
        else
          ..._vehicles.map(
            (v) => SettingsTile(
              icon: Icons.directions_car_rounded,
              title: v.name,
              subtitle: 'Tap to edit or delete',
              onTap: () => _showVehicleDialog(vehicle: v),
            ),
          ),
        SettingsTile(
          icon: Icons.add_rounded,
          title: 'Add Vehicle',
          subtitle: 'Add a new vehicle to track',
          onTap: () => _showVehicleDialog(),
        ),
      ],
    );
  }
}

enum _VehicleAction { save, delete }

class _VehicleDialogResult {
  const _VehicleDialogResult(
    this.action,
    this.name, {
    this.fuelEconomy,
    this.fuelPrice,
  });

  final _VehicleAction action;
  final String name;

  /// Null means the user left the field blank, which clears any stored value.
  final double? fuelEconomy;
  final double? fuelPrice;
}

/// Add/edit vehicle prompt. Owns its text controller so it is disposed with the
/// dialog, and returns the requested action rather than performing it.
class _VehicleDialog extends StatefulWidget {
  const _VehicleDialog({this.vehicle});

  final Vehicle? vehicle;

  @override
  State<_VehicleDialog> createState() => _VehicleDialogState();
}

class _VehicleDialogState extends State<_VehicleDialog> {
  late final TextEditingController _controller;
  late final TextEditingController _economyController;
  late final TextEditingController _priceController;

  bool get _isEditing => widget.vehicle != null;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.vehicle?.name ?? '');
    _economyController = TextEditingController(
      text: _initialNumber(widget.vehicle?.fuelEconomy),
    );
    _priceController = TextEditingController(
      text: _initialNumber(widget.vehicle?.fuelPricePerLitre),
    );
  }

  static String _initialNumber(double? value) {
    if (value == null || !value.isFinite) return '';
    return value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toString();
  }

  /// Blank or unparseable input becomes null, which clears the stored value
  /// and makes Trip Details report fuel as unavailable rather than guessing.
  static double? _parsePositive(TextEditingController controller) {
    final text = controller.text.trim();
    if (text.isEmpty) return null;
    final value = double.tryParse(text.replaceAll(',', '.'));
    if (value == null || !value.isFinite || value <= 0) return null;
    return value;
  }

  @override
  void dispose() {
    _controller.dispose();
    _economyController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(
      context,
      _VehicleDialogResult(
        _VehicleAction.save,
        name,
        fuelEconomy: _parsePositive(_economyController),
        fuelPrice: _parsePositive(_priceController),
      ),
    );
  }

  Widget _field({
    required AppColorsData colors,
    required TextEditingController controller,
    required String label,
    required String hint,
    bool autofocus = false,
    bool capitalize = false,
    bool numeric = false,
  }) {
    return TextField(
      controller: controller,
      autofocus: autofocus,
      textCapitalization: capitalize
          ? TextCapitalization.words
          : TextCapitalization.none,
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      textInputAction: TextInputAction.done,
      style: AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
      onSubmitted: (_) => _submit(),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: AppTypography.bodySmall.copyWith(
          color: colors.textSecondary,
        ),
        hintText: hint,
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.dialogBR),
      backgroundColor: colors.surfaceElevated,
      title: Text(
        _isEditing ? 'Edit Vehicle' : 'Add Vehicle',
        style: AppTypography.headlineSmall.copyWith(color: colors.textPrimary),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _field(
              colors: colors,
              controller: _controller,
              label: 'Vehicle Name',
              hint: 'e.g., Toyota Camry, Honda Civic',
              autofocus: true,
              capitalize: true,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'FUEL (OPTIONAL)',
              style: AppTypography.overline.copyWith(
                color: colors.textTertiary,
              ),
            ),
            const SizedBox(height: AppSpacing.tight),
            Text(
              'Used only to estimate fuel use in Trip Details. Leave blank to '
              'keep fuel figures unavailable.',
              style: AppTypography.bodySmall.copyWith(
                color: colors.textTertiary,
              ),
            ),
            const SizedBox(height: AppSpacing.buttonCardGap),
            _field(
              colors: colors,
              controller: _economyController,
              label: 'Fuel economy (L/100 km)',
              hint: 'e.g., 7.5',
              numeric: true,
            ),
            const SizedBox(height: AppSpacing.buttonCardGap),
            _field(
              colors: colors,
              controller: _priceController,
              label: 'Fuel price (per litre)',
              hint: 'e.g., 3.05',
              numeric: true,
            ),
          ],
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
        if (_isEditing)
          TextButton(
            onPressed: () => Navigator.pop(
              context,
              const _VehicleDialogResult(_VehicleAction.delete, ''),
            ),
            child: Text(
              'Delete',
              style: AppTypography.labelLarge.copyWith(color: colors.error),
            ),
          ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: colors.brand,
            foregroundColor: colors.textOnBrand,
            shape: const RoundedRectangleBorder(
              borderRadius: AppRadii.buttonBR,
            ),
          ),
          onPressed: _submit,
          child: Text(
            _isEditing ? 'Save' : 'Add',
            style: AppTypography.labelLarge,
          ),
        ),
      ],
    );
  }
}
