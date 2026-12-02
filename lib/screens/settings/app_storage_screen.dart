import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/models/offline_map.dart';
import 'package:car_tracker/screens/settings/offline/offline_maps_screen.dart';
import 'package:car_tracker/screens/settings/widgets/settings_section.dart';
import 'package:car_tracker/screens/settings/widgets/settings_tile.dart';
import 'package:car_tracker/services/app_storage_service.dart';
import 'package:flutter/material.dart';

class AppStorageScreen extends StatefulWidget {
  const AppStorageScreen({super.key});

  @override
  State<AppStorageScreen> createState() => _AppStorageScreenState();
}

class _AppStorageScreenState extends State<AppStorageScreen> {
  static const _service = AppStorageService();
  late var _usage = _service.measure();

  void _refresh() {
    final usage = _service.measure();
    setState(() {
      _usage = usage;
    });
  }

  Future<void> _manageOfflineMaps() async {
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => const OfflineMapsScreen()));
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return FutureBuilder<Map<AppStorageCategory, int?>>(
      future: _usage,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState != ConnectionState.done;
        final usage = snapshot.data;
        return Scaffold(
          appBar: AppBar(
            title: const Text('App Storage'),
            actions: [
              IconButton(
                tooltip: 'Refresh storage',
                onPressed: loading ? null : _refresh,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: ListView(
                  padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                  children: [
                    if (loading)
                      const LinearProgressIndicator(
                        semanticsLabel: 'Measuring app storage',
                      ),
                    if (usage != null) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg,
                          AppSpacing.lg,
                          AppSpacing.lg,
                          0,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Measured storage',
                              style: AppTypography.labelLarge.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                _totalLabel(usage),
                                style: AppTypography.displayMedium.copyWith(
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      SettingsSection(
                        title: 'Storage breakdown',
                        children: [
                          SettingsTile(
                            icon: Icons.storage_rounded,
                            title: 'Trip Database',
                            subtitle:
                                '${_size(usage[AppStorageCategory.database])} · Trips, routes, vehicles, and settings',
                          ),
                          SettingsTile(
                            icon: Icons.download_for_offline_outlined,
                            title: 'Offline Maps',
                            subtitle:
                                '${_size(usage[AppStorageCategory.offlineMaps])} · Manage imported map archives',
                            onTap: _manageOfflineMaps,
                          ),
                          SettingsTile(
                            icon: Icons.folder_outlined,
                            title: 'Exports',
                            subtitle:
                                '${_size(usage[AppStorageCategory.exports])} · Trip exports and backup folders',
                          ),
                          SettingsTile(
                            icon: Icons.layers_outlined,
                            title: 'Map Tile Cache',
                            subtitle:
                                '${_size(usage[AppStorageCategory.mapCache])} · Online map tiles saved temporarily',
                          ),
                        ],
                      ),
                    ] else if (!loading)
                      const Padding(
                        padding: EdgeInsets.all(AppSpacing.lg),
                        child: Text(
                          'Could not measure storage. Try refreshing.',
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  static String _totalLabel(Map<AppStorageCategory, int?> usage) {
    final measured = usage.values.whereType<int>();
    if (measured.isEmpty) return 'Unavailable';
    final size = _size(measured.fold<int>(0, (total, bytes) => total + bytes));
    return measured.length < usage.length ? 'At least $size' : size;
  }

  static String _size(int? bytes) => switch (bytes) {
    null => 'Unavailable',
    < 1024 => '$bytes B',
    _ => OfflineMap.formatBytes(bytes),
  };
}
