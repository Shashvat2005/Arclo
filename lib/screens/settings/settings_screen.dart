import 'dart:convert';
import 'dart:io';

import 'package:car_tracker/core/navigation/navigation_availability.dart';
import 'package:car_tracker/database/dao/vehicle_dao.dart';
import 'package:car_tracker/design/brand/arclo_brand.dart';
import 'package:car_tracker/design/brand/trace_mark.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/providers/theme_provider.dart';
import 'package:car_tracker/repository/vehicle_repository.dart';
import 'package:car_tracker/screens/settings/app_storage_screen.dart';
import 'package:car_tracker/screens/settings/search/settings_search_entry.dart';
import 'package:car_tracker/screens/settings/search/settings_search_screen.dart';
import 'package:car_tracker/screens/settings/widgets/settings_section.dart';
import 'package:car_tracker/screens/settings/widgets/settings_tile.dart';
import 'package:car_tracker/screens/settings/widgets/theme_selector.dart';
import 'package:car_tracker/screens/settings/widgets/maps_section.dart';
import 'package:car_tracker/screens/settings/widgets/navigation_section.dart';
import 'package:car_tracker/screens/settings/widgets/tracking_section.dart';
import 'package:car_tracker/screens/settings/widgets/tracking_tuning_screen.dart';
import 'package:car_tracker/screens/vehicles/vehicle_details_screen.dart';
import 'package:car_tracker/screens/vehicles/vehicle_editor_screen.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:car_tracker/services/export/trip_export_files.dart';
import 'package:car_tracker/services/export/library_backup_service.dart';
import 'package:car_tracker/services/import/trip_import_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _anchors = {
    for (final entry in SettingsSearchEntry.values)
      if (!entry.isAdvanced) entry: GlobalKey(),
  };

  /// Bottom padding so the last section clears the floating nav bar.
  static const double _listBottomInset =
      AppSpacing.navBarBottomInset + AppSpacing.navBarHeight + AppSpacing.lg;

  Future<void> _searchSettings() async {
    final navigator = Navigator.of(context);
    final route = MaterialPageRoute<SettingsSearchEntry>(
      builder: (_) => const SettingsSearchScreen(),
    );
    final selected = await navigator.push(route);
    await route.completed;
    if (!mounted || !navigator.mounted || selected == null) return;

    if (selected.isAdvanced) {
      await navigator.push<void>(
        MaterialPageRoute(
          builder: (_) => TrackingTuningScreen(initialSetting: selected),
        ),
      );
      return;
    }

    final target = _anchors[selected]?.currentContext;
    if (target == null || !target.mounted) return;
    await Scrollable.ensureVisible(target);
    if (!mounted ||
        !target.mounted ||
        selected == SettingsSearchEntry.clearTrips) {
      return;
    }
    // Open the same picker or page that tapping the visible row would open.
    final row = target.widget;
    if (row is SettingsTile) row.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final themeProvider = context.watch<ThemeProvider>();

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: _listBottomInset),
              // Search needs an anchor even when its setting is offscreen.
              child: Column(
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
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.md,
                      AppSpacing.md,
                      0,
                    ),
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        alignment: AlignmentDirectional.centerStart,
                        minimumSize: const Size(double.infinity, 48),
                        backgroundColor: colors.surfaceBase,
                        foregroundColor: colors.textSecondary,
                        side: BorderSide(color: colors.border),
                        shape: const RoundedRectangleBorder(
                          borderRadius: AppRadii.inputBR,
                        ),
                      ),
                      icon: const Icon(Icons.search_rounded),
                      label: const Text('Search Settings'),
                      onPressed: _searchSettings,
                    ),
                  ),
                  TrackingSection(searchAnchors: _anchors),
                  MapsSection(searchAnchors: _anchors),
                  SettingsSection(
                    title: 'Appearance',
                    children: [
                      // Single child, so no divider splits the label from its control.
                      Column(
                        key: _anchors[SettingsSearchEntry.theme],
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
                        key: _anchors[SettingsSearchEntry.about],
                        icon: Icons.info_outline_rounded,
                        title: 'About',
                        subtitle: 'Version 1.0.0',
                        onTap: () => _showAboutDialog(context),
                      ),
                      // What the app actually does with the user's data, stated as
                      // fact rather than as a link to a document that does not
                      // exist yet. Both of these were tiles with an empty onTap.
                      SettingsTile(
                        key: _anchors[SettingsSearchEntry.privacy],
                        icon: Icons.privacy_tip_outlined,
                        iconColor: colors.success,
                        title: 'Privacy',
                        subtitle: 'Where your data goes',
                        onTap: () => _showPrivacyDialog(context),
                      ),
                    ],
                  ),
                  _VehiclesSection(
                    key: _anchors[SettingsSearchEntry.vehicles],
                    addVehicleKey: _anchors[SettingsSearchEntry.addVehicle],
                  ),
                  // Navigation is frozen for V1.0. Its settings configure a feature
                  // the user cannot reach, so they are hidden outright rather than
                  // shown disabled — see NavigationAvailability.
                  if (NavigationAvailability.isEnabled)
                    const NavigationSection(),
                  SettingsSection(
                    title: 'Data',
                    children: [
                      SettingsTile(
                        key: _anchors[SettingsSearchEntry.storage],
                        icon: Icons.storage_rounded,
                        title: 'App Storage',
                        subtitle:
                            'See space used by maps, trips, exports, and cache',
                        onTap: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => const AppStorageScreen(),
                          ),
                        ),
                      ),
                      SettingsTile(
                        key: _anchors[SettingsSearchEntry.exportData],
                        icon: Icons.download_outlined,
                        title: 'Export Data',
                        subtitle: 'Export your trips as GPX, JSON, and CSV',
                        onTap: () => _exportData(context),
                      ),
                      _ImportDataTile(
                        importDataKey: _anchors[SettingsSearchEntry.importData],
                        importFolderKey:
                            _anchors[SettingsSearchEntry.importFolder],
                        onMessage: (message) => _showSnackBar(
                          ScaffoldMessenger.of(context),
                          message,
                        ),
                      ),
                      SettingsTile(
                        key: _anchors[SettingsSearchEntry.shareBackup],
                        icon: Icons.ios_share_rounded,
                        title: 'Share Library Backup',
                        subtitle:
                            'Save trips, collections, vehicles, and fuel history in one file',
                        onTap: _shareBackup,
                      ),
                      SettingsTile(
                        key: _anchors[SettingsSearchEntry.restoreBackup],
                        icon: Icons.settings_backup_restore_rounded,
                        iconColor: colors.warning,
                        title: 'Restore Library Backup',
                        subtitle:
                            'Replace the trip and vehicle library from a backup file',
                        onTap: _restoreBackup,
                      ),
                      SettingsTile(
                        key: _anchors[SettingsSearchEntry.clearTrips],
                        icon: Icons.delete_outline_rounded,
                        title: 'Clear Completed Trips',
                        subtitle: 'Permanently delete finished trips',
                        titleColor: colors.error,
                        iconColor: colors.error,
                        onTap: () => _showClearTripsDialog(context),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// What leaves the device, and when.
  void _showPrivacyDialog(BuildContext context) {
    final colors = AppColors.of(context);
    final policy = Uri.tryParse(
      const String.fromEnvironment('ARCLO_PRIVACY_POLICY_URL'),
    );

    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: colors.surfaceElevated,
        title: Text(
          'Privacy',
          style: AppTypography.headlineSmall.copyWith(
            color: colors.textPrimary,
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final line in const [
                'Your trips, routes, stops, vehicles and saved places are '
                    'stored on this device. No account is required.',
                'Arclo uses location to show your position on the map. An '
                    'active trip can keep recording while the screen is '
                    'locked or another app is open.',
                'Online maps send tile requests for the area you view to the '
                    'provider selected in Settings › Maps. That provider '
                    'receives your IP address. Place name and address searches send '
                    'your query and the map center to MapTiler when configured. '
                    'Coordinate searches and dropping a pin work locally.',
                'Exports and library backups may contain precise locations '
                    'and vehicle details. Exported copies can remain in Files '
                    'or with anyone you share them with after you delete a trip.',
              ]) ...[
                Text(
                  line,
                  style: AppTypography.bodyMedium.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.buttonCardGap),
              ],
            ],
          ),
        ),
        actions: [
          if (policy != null &&
              policy.scheme == 'https' &&
              policy.host.isNotEmpty &&
              policy.userInfo.isEmpty)
            TextButton(
              onPressed: () async {
                try {
                  if (await launchUrl(
                    policy,
                    mode: LaunchMode.externalApplication,
                  )) {
                    return;
                  }
                } on PlatformException {
                  // Keep the local privacy notice available if the browser fails.
                }
                if (!context.mounted) return;
                _showSnackBar(
                  ScaffoldMessenger.of(context),
                  'Could not open the privacy policy.',
                );
              },
              child: const Text('Read Privacy Policy'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'Close',
              style: AppTypography.labelLarge.copyWith(color: colors.brand),
            ),
          ),
        ],
      ),
    );
  }

  void _showAboutDialog(BuildContext context) {
    final colors = AppColors.of(context);

    showAboutDialog(
      context: context,
      applicationName: Arclo.name,
      applicationVersion: '1.0.0',
      applicationIcon: const TraceMark(size: AppSpacing.xxl),
      children: [
        Text(
          '${Arclo.tagline} Recorded on this device, drawn on your map.',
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
        title: 'Clear Completed Trips',
        message:
            'Permanently delete finished trips and their routes? Active and interrupted trips can still be resumed.',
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
      final deleted = await TripService.instance.clearAllTrips();
      if (!context.mounted) return;
      Navigator.pop(context);
      _showSnackBar(
        messenger,
        deleted == 0
            ? 'No completed trips to clear'
            : 'Completed trips cleared',
      );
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

  Future<T?> _runBackup<T>(Future<T> Function() operation) async {
    _showProgress(context);
    try {
      return await operation();
    } catch (error) {
      if (mounted) {
        _showSnackBar(ScaffoldMessenger.of(context), switch (error) {
          StateError(:final message) => message.toString(),
          FormatException(:final message) => message,
          _ => 'Could not complete the library backup operation.',
        });
      }
      return null;
    } finally {
      if (mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _shareBackup() async {
    final file = await _runBackup(const LibraryBackupService().exportBackup);
    if (!mounted || file == null) return;
    final box = context.findRenderObject() as RenderBox?;
    final origin = box != null && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/json')],
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      if (mounted) {
        _showSnackBar(
          ScaffoldMessenger.of(context),
          'Backup saved. Could not open sharing.',
        );
      }
    }
  }

  Future<void> _restoreBackup() async {
    if (TripService.instance.isRecording) {
      _showSnackBar(
        ScaffoldMessenger.of(context),
        'Save or discard the current trip first.',
      );
      return;
    }
    final List<PlatformFile> files;
    try {
      files = await FilePicker.pickFiles(
        dialogTitle: 'Choose an Arclo library backup',
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
    } catch (_) {
      if (mounted) {
        _showSnackBar(
          ScaffoldMessenger.of(context),
          'Could not open the backup picker.',
        );
      }
      return;
    }
    if (!mounted || files.isEmpty) return;
    final selected = files.single;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => SettingsDialogShell(
        title: 'Replace Library?',
        message:
            'Restoring this backup replaces the trips, collections, vehicles, and fuel history on this device.',
        confirmLabel: 'Replace Library',
        isDestructive: true,
        onConfirm: () => Navigator.pop(dialogContext, true),
      ),
    );
    if (!mounted || confirmed != true) return;
    final restored = await _runBackup(() async {
      final contents = await utf8.decoder
          .bind(selected.readAsByteStream())
          .join();
      await TripImportService.instance.restoreLibraryBackup(contents);
      return true;
    });
    if (mounted && restored == true) {
      _showSnackBar(ScaffoldMessenger.of(context), 'Library restored');
    }
  }

  /// Blocking progress overlay. Uses the translucent material because it sits
  /// over the content it is acting on.
  void _showProgress(BuildContext context) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: Center(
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

class _ImportDataTile extends StatefulWidget {
  const _ImportDataTile({
    required this.onMessage,
    this.importDataKey,
    this.importFolderKey,
  });

  final ValueChanged<String> onMessage;
  final Key? importDataKey;
  final Key? importFolderKey;

  @override
  State<_ImportDataTile> createState() => _ImportDataTileState();
}

class _ImportDataTileState extends State<_ImportDataTile> {
  static const _folderPicker = MethodChannel('arclo/trip_folder');

  bool _busy = false;

  Future<TripImportResult?> _importFiles() async {
    final files = await FilePicker.pickFiles(dialogTitle: 'Choose trip files');
    if (files.isEmpty || !mounted) return null;
    return TripImportService.instance.importFiles([
      for (final file in files)
        (
          name: file.name,
          read: () => utf8.decoder.bind(file.readAsByteStream()).join(),
        ),
    ]);
  }

  Future<TripImportResult?> _importFolder() async {
    if (Platform.isAndroid) {
      final documents = await getApplicationDocumentsDirectory();
      final exports = await documents
          .list(followLinks: false)
          .where(
            (entry) =>
                entry is Directory &&
                TripExportFiles.isBulkDirectoryName(path.basename(entry.path)),
          )
          .cast<Directory>()
          .toList();
      exports.sort((a, b) => b.path.compareTo(a.path));
      if (!mounted) return null;
      if (exports.isNotEmpty) {
        final selection = await showDialog<({Directory? folder})>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('Choose Export Folder'),
            children: [
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, (folder: null)),
                child: const Text('Browse folders…'),
              ),
              for (final folder in exports)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, (folder: folder)),
                  child: Text(path.basename(folder.path)),
                ),
            ],
          ),
        );
        if (!mounted || selection == null) return null;
        if (selection.folder case final folder?) {
          return TripImportService.instance.importExportFolder(folder);
        }
      }
    }

    final useMobilePicker = Platform.isAndroid || Platform.isIOS;
    final selected = useMobilePicker
        ? await _folderPicker.invokeMethod<String>('pickExportFolder')
        : await FilePicker.getDirectoryPath(
            dialogTitle: 'Choose export folder',
          );
    if (selected == null) return null;
    final folder = Directory(selected);
    try {
      if (!mounted) return null;
      return await TripImportService.instance.importExportFolder(folder);
    } finally {
      if (useMobilePicker) {
        try {
          await folder.delete(recursive: true);
        } on FileSystemException {
          debugPrint('Could not remove the temporary trip import folder.');
        }
      }
    }
  }

  Future<void> _import(Future<TripImportResult?> Function() pick) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await pick();
      if (result == null || !mounted) return;

      final messages = [
        if (result.imported == 1) '1 trip imported',
        if (result.imported > 1) '${result.imported} trips imported',
        if (result.routesAdded == 1) '1 route added',
        if (result.routesAdded > 1) '${result.routesAdded} routes added',
        if (result.duplicates == 1) '1 duplicate skipped',
        if (result.duplicates > 1) '${result.duplicates} duplicates skipped',
        if (result.failures.length == 1) result.failures.single,
        if (result.failures.length > 1)
          '${result.failures.length} files could not be imported',
      ];
      widget.onMessage(messages.join(' · '));
    } catch (error) {
      debugPrint('Trip file picker failed (${error.runtimeType})');
      if (mounted) widget.onMessage('Could not open the selected trip data.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SettingsTile(
        key: widget.importDataKey,
        icon: Icons.upload_file_outlined,
        iconColor: AppColors.of(context).success,
        title: 'Import Data',
        subtitle: _busy
            ? 'Importing trips…'
            : 'Choose one or more GPX, JSON, or CSV files',
        onTap: _busy ? null : () => _import(_importFiles),
      ),
      SettingsTile(
        key: widget.importFolderKey,
        icon: Icons.folder_open_rounded,
        iconColor: AppColors.of(context).success,
        title: 'Import Export Folder',
        subtitle: 'Restore trips from a folder created by Export Data',
        onTap: _busy ? null : () => _import(_importFolder),
      ),
    ],
  );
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
  const _VehiclesSection({super.key, this.addVehicleKey});

  final Key? addVehicleKey;

  @override
  State<_VehiclesSection> createState() => _VehiclesSectionState();
}

class _VehiclesSectionState extends State<_VehiclesSection> {
  List<Vehicle> _vehicles = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    TripImportService.instance.addListener(_loadVehicles);
    _loadVehicles();
  }

  @override
  void dispose() {
    TripImportService.instance.removeListener(_loadVehicles);
    super.dispose();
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
      MaterialPageRoute(builder: (_) => VehicleDetailsScreen(vehicle: vehicle)),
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
              subtitle:
                  [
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
          key: widget.addVehicleKey,
          icon: Icons.add_rounded,
          title: 'Add Vehicle',
          subtitle: 'Add a new vehicle to track',
          onTap: _addVehicle,
        ),
      ],
    );
  }
}
