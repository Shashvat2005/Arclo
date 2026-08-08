import 'package:car_tracker/providers/theme_provider.dart';
import 'package:car_tracker/screens/settings/widgets/settings_section.dart';
import 'package:car_tracker/screens/settings/widgets/settings_tile.dart';
import 'package:car_tracker/screens/settings/widgets/theme_selector.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final themeProvider = context.watch<ThemeProvider>();

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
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
                  onTap: () {},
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
      applicationIcon: const Icon(Icons.directions_car_filled_rounded, size: 48, color: Color(0xFF2563EB)),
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
        content: const Text('This will permanently delete all your trip history. This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () {
              Navigator.pop(context);
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}