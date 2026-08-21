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
import 'package:car_tracker/screens/settings/widgets/maps_section.dart';
import 'package:car_tracker/screens/settings/widgets/tracking_section.dart';
import 'package:car_tracker/screens/vehicles/vehicle_details_screen.dart';
import 'package:car_tracker/screens/vehicles/vehicle_editor_screen.dart';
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
            const TrackingSection(),
            const MapsSection(),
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

  /// Opens the full profile for a vehicle. Reloads on return so a rename or a
  /// default change shows immediately.
  Future<void> _openVehicle(Vehicle vehicle) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => VehicleDetailsScreen(vehicle: vehicle),
      ),
    );
    if (changed == true) _loadVehicles();
  }

  Future<void> _addVehicle() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const VehicleEditorScreen()),
    );
    if (saved == true) _loadVehicles();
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
              subtitle: [
                if (v.isDefault) 'Default',
                if (v.hasDescriptor) v.descriptor,
              ].join(' · ').isEmpty
                  ? 'Tap to view and edit'
                  : [
                      if (v.isDefault) 'Default',
                      if (v.hasDescriptor) v.descriptor,
                    ].join(' · '),
              onTap: () => _openVehicle(v),
            ),
          ),
        SettingsTile(
          icon: Icons.add_rounded,
          title: 'Add Vehicle',
          subtitle: 'Add a new vehicle to track',
          onTap: _addVehicle,
        ),
      ],
    );
  }
}
