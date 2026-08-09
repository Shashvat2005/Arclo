import 'package:car_tracker/database/dao/vehicle_dao.dart';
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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final themeProvider = context.watch<ThemeProvider>();

    return Scaffold(
      backgroundColor: isDark
          ? const Color(0xFF121212)
          : const Color(0xFFF8FAFC),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
              child: Text(
                'Settings',
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  color: isDark ? Colors.white : const Color(0xFF111318),
                  letterSpacing: -0.5,
                ),
              ),
            ),
            SettingsSection(
              title: 'Appearance',
              children: [
                SettingsTile(
                  icon: Icons.dark_mode_rounded,
                  title: 'Dark Mode',
                  subtitle: 'Choose your preferred theme',
                  trailing: ThemeSelector(
                    currentMode: themeProvider.themeMode,
                    onChanged: themeProvider.setThemeMode,
                    compact: true,
                  ),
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
            _VehiclesSection(),
            SettingsSection(
              title: 'Data',
              children: [
                SettingsTile(
                  icon: Icons.delete_outline_rounded,
                  title: 'Clear All Trips',
                  subtitle: 'Permanently delete all trip history',
                  titleColor: Colors.red,
                  iconColor: Colors.red,
                  onTap: () => _showClearTripsDialog(context),
                ),
                SettingsTile(
                  icon: Icons.download_outlined,
                  title: 'Export Data',
                  subtitle: 'Export your trips as GPX/CSV',
                  onTap: () => _exportData(context),
                ),
              ],
            ),
            const SizedBox(height: 100),
          ],
        ),
      ),
    );
  }

  void _showAboutDialog(BuildContext context) {
    showAboutDialog(
      context: context,
      applicationName: 'Car Tracker',
      applicationVersion: '1.0.0',
      applicationIcon: const Icon(
        Icons.directions_car_filled_rounded,
        size: 48,
        color: Color(0xFF2563EB),
      ),
      children: [
        const Text('A simple and elegant app to track your drives.'),
        const SizedBox(height: 16),
        const Text('Built with Flutter'),
      ],
    );
  }

  void _showClearTripsDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear All Trips'),
        content: const Text(
          'This will permanently delete all your trip history. This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              Navigator.pop(context);
              await _clearAllTrips(context);
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  Future<void> _clearAllTrips(BuildContext context) async {
    // Show loading indicator
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );

    try {
      await TripService.instance.clearAllTrips();
      if (!context.mounted) return;
      Navigator.pop(context); // Close loading dialog
      _showSnackBar(context, 'All trips cleared successfully');
    } catch (e) {
      if (!context.mounted) return;
      Navigator.pop(context); // Close loading dialog
      _showSnackBar(context, 'Failed to clear trips: $e');
    }
  }

  Future<void> _exportData(BuildContext context) async {
    // Show loading indicator
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );

    try {
      final exportPath = await TripService.instance.exportAllTrips();
      if (!context.mounted) return;
      Navigator.pop(context); // Close loading dialog
      _showSnackBar(context, 'Data exported to: $exportPath');
    } catch (e) {
      if (!context.mounted) return;
      Navigator.pop(context); // Close loading dialog
      _showSnackBar(context, 'Failed to export data: $e');
    }
  }

  void _showSnackBar(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
    );
  }
}

class _VehiclesSection extends StatefulWidget {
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

  Future<void> _showVehicleDialog({Vehicle? vehicle}) async {
    final controller = TextEditingController(text: vehicle?.name ?? '');
    final isEditing = vehicle != null;

    final result = await showDialog<Vehicle>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isEditing ? 'Edit Vehicle' : 'Add Vehicle'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Vehicle Name',
            hintText: 'e.g., Toyota Camry, Honda Civic',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          if (isEditing)
            TextButton(
              onPressed: () async {
                final repo = VehicleRepository(VehicleDao());
                final vehicleId = vehicle.id;
                if (vehicleId != null) {
                  await repo.deleteVehicle(vehicleId);
                }
                if (mounted) Navigator.pop(context, null);
              },
              child: const Text('Delete', style: TextStyle(color: Colors.red)),
            ),
          FilledButton(
            onPressed: () async {
              final name = controller.text.trim();
              if (name.isNotEmpty) {
                final repo = VehicleRepository(VehicleDao());
                if (isEditing) {
                  final updated = vehicle.copyWith(name: name);
                  await repo.updateVehicle(updated);
                  if (mounted) Navigator.pop(context, updated);
                } else {
                  final newVehicle = Vehicle(name: name);
                  final id = await repo.addVehicle(newVehicle);
                  if (mounted)
                    Navigator.pop(context, newVehicle.copyWith(id: id));
                }
              }
            },
            child: Text(isEditing ? 'Save' : 'Add'),
          ),
        ],
      ),
    );

    if (result != null) {
      _loadVehicles();
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSection(
      title: 'Vehicles',
      children: [
        if (_loading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: CircularProgressIndicator(),
            ),
          )
        else
          ..._vehicles.map(
            (v) => _VehicleTile(
              vehicle: v,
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

class _VehicleTile extends StatelessWidget {
  final Vehicle vehicle;
  final VoidCallback onTap;

  const _VehicleTile({required this.vehicle, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: const Color(
                    0xFF2563EB,
                  ).withValues(alpha: isDark ? 0.16 : 0.09),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: Icon(
                    Icons.directions_car_rounded,
                    size: 20,
                    color: const Color(0xFF2563EB),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      vehicle.name,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white : const Color(0xFF111318),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Tap to edit or delete',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: isDark ? Colors.white60 : Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: isDark ? Colors.white38 : Colors.black38,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
