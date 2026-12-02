import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/screens/settings/search/settings_search_entry.dart';
import 'package:car_tracker/screens/settings/widgets/settings_section.dart';
import 'package:car_tracker/screens/settings/widgets/settings_tile.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:flutter/material.dart';

class SettingsSearchScreen extends StatefulWidget {
  const SettingsSearchScreen({super.key});

  @override
  State<SettingsSearchScreen> createState() => _SettingsSearchScreenState();
}

class _SettingsSearchScreenState extends State<SettingsSearchScreen> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  bool _isAvailable(SettingsSearchEntry entry, BuildContext context) {
    final maps = MapSettingsService.instance;
    return switch (entry) {
      SettingsSearchEntry.mapStyle => maps.config.hasStyleChoice,
      SettingsSearchEntry.mapTilerKey => maps.kind.requiresApiKey,
      SettingsSearchEntry.customProvider => maps.kind == MapProviderKind.custom,
      SettingsSearchEntry.gpsActivity =>
        Theme.of(context).platform == TargetPlatform.iOS,
      _ => true,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Search Settings')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListenableBuilder(
              listenable: Listenable.merge([
                _query,
                MapSettingsService.instance,
              ]),
              builder: (context, _) {
                final query = _query.text.trim();
                final results = query.isEmpty
                    ? const [
                        SettingsSearchEntry.accuracy,
                        SettingsSearchEntry.markerColor,
                        SettingsSearchEntry.offlineMaps,
                        SettingsSearchEntry.storage,
                      ]
                    : SettingsSearchEntry.search(
                        query,
                        SettingsSearchEntry.values.where(
                          (entry) => _isAvailable(entry, context),
                        ),
                      );
                void select(SettingsSearchEntry entry) =>
                    Navigator.of(context).pop(entry);

                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                      ),
                      child: TextField(
                        controller: _query,
                        autofocus: true,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) {
                          if (query.isNotEmpty && results.isNotEmpty) {
                            select(results.first);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: 'Search settings',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: query.isEmpty
                              ? null
                              : IconButton(
                                  onPressed: _query.clear,
                                  tooltip: 'Clear search',
                                  icon: const Icon(Icons.close_rounded),
                                ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: results.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.lg),
                                child: Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    'No matching settings',
                                    style: AppTypography.bodyMedium.copyWith(
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            )
                          : ListView(
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              padding: const EdgeInsets.only(
                                bottom: AppSpacing.lg,
                              ),
                              children: [
                                SettingsSection(
                                  title: query.isEmpty
                                      ? 'Suggested settings'
                                      : 'Results',
                                  children: [
                                    for (final entry in results)
                                      SettingsTile(
                                        icon: _iconFor(entry),
                                        title: entry.title,
                                        subtitle: entry.section,
                                        onTap: () => select(entry),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  static IconData _iconFor(SettingsSearchEntry entry) =>
      switch (entry.section) {
        'Tracking' => Icons.gps_fixed_rounded,
        'Advanced Tracking' => Icons.tune_rounded,
        'Maps' => Icons.map_outlined,
        'Appearance' => Icons.palette_outlined,
        'Vehicles' => Icons.directions_car_outlined,
        'Data' => Icons.storage_rounded,
        _ => Icons.settings_outlined,
      };
}
