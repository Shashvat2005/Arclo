import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/offline_map.dart';
import 'package:car_tracker/screens/settings/offline/import_map_sheet.dart';
import 'package:car_tracker/screens/settings/widgets/settings_section.dart';
import 'package:car_tracker/screens/settings/widgets/settings_tile.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/offline_map_service.dart';
import 'package:flutter/material.dart';

/// Manages the maps stored on this device.
///
/// Grouped the way the rest of Settings is, and split by how each map got
/// here: a file the user supplied and a region the app downloaded carry
/// different expectations, and neither is a tile that happened to be cached.
class OfflineMapsScreen extends StatefulWidget {
  const OfflineMapsScreen({super.key, this.service, this.settings});

  final OfflineMapService? service;
  final MapSettingsService? settings;

  @override
  State<OfflineMapsScreen> createState() => _OfflineMapsScreenState();
}

class _OfflineMapsScreenState extends State<OfflineMapsScreen> {
  OfflineMapService get _service =>
      widget.service ?? OfflineMapService.instance;

  MapSettingsService get _settings =>
      widget.settings ?? MapSettingsService.instance;

  @override
  void initState() {
    super.initState();
    if (!_service.isLoaded) _service.load();
  }

  Future<void> _import() async {
    final imported = await showImportMapSheet(context, service: _service);
    if (imported == null || !mounted) return;

    // The resolver is told immediately, so a map imported here is usable on
    // Home without a restart.
    _settings.setOfflineMaps(_service.maps);
  }

  Future<void> _use(OfflineMap map) async {
    await _settings.setPreferredOfflineMap(map.id);
    _settings.setOfflineMaps(_service.maps);
    if (!mounted) return;

    _announce('${map.name} is now the offline map');
  }

  Future<void> _rename(OfflineMap map) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(initial: map.name),
    );

    if (name == null || map.id == null) return;
    await _service.rename(map.id!, name);
    if (!mounted) return;
    _settings.setOfflineMaps(_service.maps);
  }

  Future<void> _delete(OfflineMap map) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _ConfirmDialog(
        title: 'Delete ${map.name}?',
        message:
            'This removes the map and frees ${map.sizeLabel}. It cannot be '
            'undone.',
        confirmLabel: 'Delete',
      ),
    );

    if (confirmed != true || map.id == null) return;

    await _service.delete(map.id!);
    if (!mounted) return;
    _settings.setOfflineMaps(_service.maps);
  }

  Future<void> _deleteAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _ConfirmDialog(
        title: 'Delete all offline maps?',
        message:
            'This removes every map on this device and frees '
            '${_service.totalSizeLabel}. It cannot be undone.',
        confirmLabel: 'Delete All',
      ),
    );

    if (confirmed != true) return;

    await _service.deleteAll();
    if (!mounted) return;
    _settings.setOfflineMaps(_service.maps);
  }

  void _announce(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: Text('Offline Maps', style: AppTypography.headlineSmall),
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: ListenableBuilder(
        listenable: _service,
        builder: (context, _) {
          final maps = _service.maps;
          final imported = maps
              .where((map) => map.origin == OfflineMapOrigin.imported)
              .toList();
          final downloaded = maps
              .where((map) => map.origin == OfflineMapOrigin.downloaded)
              .toList();

          return ListView(
            padding: const EdgeInsets.only(bottom: AppSpacing.section),
            children: [
              _StorageSummary(service: _service),

              SettingsSection(
                title: 'Add a map',
                children: [
                  SettingsTile(
                    icon: Icons.file_download_outlined,
                    title: 'Import Map',
                    subtitle:
                        'Choose an MBTiles or PMTiles archive from Files, '
                        'iCloud Drive or another app.',
                    onTap: _import,
                  ),
                ],
              ),

              if (maps.isEmpty)
                const _EmptyState()
              else ...[
                if (downloaded.isNotEmpty)
                  _MapGroup(
                    title: 'Downloaded',
                    maps: downloaded,
                    activeId: _settings.preferredOfflineMapId,
                    onUse: _use,
                    onRename: _rename,
                    onDelete: _delete,
                  ),
                if (imported.isNotEmpty)
                  _MapGroup(
                    title: 'Imported',
                    maps: imported,
                    activeId: _settings.preferredOfflineMapId,
                    onUse: _use,
                    onRename: _rename,
                    onDelete: _delete,
                  ),

                SettingsSection(
                  title: 'Storage',
                  children: [
                    SettingsTile(
                      icon: Icons.delete_outline_rounded,
                      title: 'Delete All Maps',
                      subtitle: 'Frees ${_service.totalSizeLabel}',
                      titleColor: colors.error,
                      iconColor: colors.error,
                      onTap: _deleteAll,
                    ),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// How much space the maps take.
class _StorageSummary extends StatelessWidget {
  const _StorageSummary({required this.service});

  final OfflineMapService service;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Container(
      margin: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.md,
        0,
      ),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.surfaceBase,
        borderRadius: AppRadii.cardBR,
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: [
          Icon(
            Icons.sd_storage_outlined,
            size: AppSpacing.iconLg,
            color: colors.brand,
          ),
          const SizedBox(width: AppSpacing.buttonCardGap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Storage Used',
                  style: AppTypography.labelSmall.copyWith(
                    color: colors.textTertiary,
                  ),
                ),
                Text(
                  service.totalSizeLabel,
                  style: AppTypography.headlineSmall.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          Text(
            service.maps.length == 1 ? '1 map' : '${service.maps.length} maps',
            style: AppTypography.labelMedium.copyWith(
              color: colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _MapGroup extends StatelessWidget {
  const _MapGroup({
    required this.title,
    required this.maps,
    required this.activeId,
    required this.onUse,
    required this.onRename,
    required this.onDelete,
  });

  final String title;
  final List<OfflineMap> maps;
  final int? activeId;
  final ValueChanged<OfflineMap> onUse;
  final ValueChanged<OfflineMap> onRename;
  final ValueChanged<OfflineMap> onDelete;

  @override
  Widget build(BuildContext context) {
    return SettingsSection(
      title: title,
      children: [
        for (final map in maps)
          _MapRow(
            map: map,
            isActive: map.id == activeId,
            onUse: () => onUse(map),
            onRename: () => onRename(map),
            onDelete: () => onDelete(map),
          ),
      ],
    );
  }
}

class _MapRow extends StatelessWidget {
  const _MapRow({
    required this.map,
    required this.isActive,
    required this.onUse,
    required this.onRename,
    required this.onDelete,
  });

  final OfflineMap map;
  final bool isActive;
  final VoidCallback onUse;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final broken = !map.isUsable;

    return Semantics(
      button: true,
      label:
          '${map.name}. ${map.format.label}, ${map.sizeLabel}. '
          '${broken ? map.status.label : (isActive ? 'In use' : map.status.label)}',
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => _showActions(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.buttonCardGap,
              ),
              child: Row(
                children: [
                  Icon(
                    broken ? Icons.error_outline_rounded : Icons.map_outlined,
                    size: AppSpacing.iconMd,
                    color: broken ? colors.error : colors.brand,
                  ),
                  const SizedBox(width: AppSpacing.buttonCardGap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          map.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.labelLarge.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${map.format.label} · ${map.sizeLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.bodySmall.copyWith(
                            color: colors.textTertiary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          broken ? map.status.message : map.status.label,
                          maxLines: 2,
                          style: AppTypography.labelSmall.copyWith(
                            color: broken ? colors.error : colors.success,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isActive && !broken) ...[
                    const SizedBox(width: AppSpacing.tight),
                    Icon(
                      Icons.check_circle_rounded,
                      size: AppSpacing.iconSm,
                      color: colors.brand,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showActions(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (sheetContext) => _ActionSheet(
        map: map,
        canUse: map.isUsable,
        onUse: () {
          Navigator.pop(sheetContext);
          onUse();
        },
        onRename: () {
          Navigator.pop(sheetContext);
          onRename();
        },
        onDelete: () {
          Navigator.pop(sheetContext);
          onDelete();
        },
      ),
    );
  }
}

class _ActionSheet extends StatelessWidget {
  const _ActionSheet({
    required this.map,
    required this.canUse,
    required this.onUse,
    required this.onRename,
    required this.onDelete,
  });

  final OfflineMap map;
  final bool canUse;
  final VoidCallback onUse;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return TranslucentSurface(
      material: TranslucentMaterial.thick,
      borderRadius: AppRadii.sheetBR,
      child: Container(
        color: colors.surfaceOverlay.withValues(alpha: 0.92),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.buttonCardGap,
              AppSpacing.lg,
              AppSpacing.md,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.borderStrong,
                      borderRadius: BorderRadius.circular(AppRadii.sheetHandle),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Semantics(
                  header: true,
                  child: Text(
                    map.name,
                    style: AppTypography.headlineMedium.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                _Detail(label: 'Format', value: map.format.label),
                _Detail(label: 'Type', value: map.format.kind.label),
                _Detail(label: 'Size', value: map.sizeLabel),
                _Detail(label: 'Zoom', value: map.zoomLabel),
                _Detail(
                  label: 'Coverage',
                  value: map.bounds?.describe() ?? 'Not declared',
                ),
                _Detail(label: 'Added', value: _formatDate(map.createdAt)),
                _Detail(label: 'Status', value: map.status.label),
                const SizedBox(height: AppSpacing.md),
                if (canUse)
                  SpringButton(
                    onPressed: onUse,
                    label: 'Use This Map',
                    fullWidth: true,
                    hapticType: HapticType.mediumImpact,
                  ),
                const SizedBox(height: AppSpacing.tight),
                SpringButton(
                  onPressed: onRename,
                  label: 'Rename',
                  variant: SpringButtonVariant.secondary,
                  fullWidth: true,
                ),
                const SizedBox(height: AppSpacing.tight),
                SpringButton(
                  onPressed: onDelete,
                  label: 'Delete',
                  variant: SpringButtonVariant.destructive,
                  fullWidth: true,
                  hapticType: HapticType.warning,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _formatDate(DateTime date) =>
      '${date.day}/${date.month}/${date.year}';
}

class _Detail extends StatelessWidget {
  const _Detail({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: AppTypography.bodySmall.copyWith(
                color: colors.textTertiary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: AppTypography.bodySmall.copyWith(
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.section),
      child: Column(
        children: [
          Icon(
            Icons.map_outlined,
            size: AppSpacing.iconXxl,
            color: colors.textTertiary,
          ),
          const SizedBox(height: AppSpacing.buttonCardGap),
          Text(
            'No offline maps yet',
            style: AppTypography.labelLarge.copyWith(color: colors.textPrimary),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Import an MBTiles or PMTiles archive to use the map with no '
            'connection. Recording works offline either way.',
            style: AppTypography.bodySmall.copyWith(
              color: colors.textSecondary,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.initial});

  final String initial;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.dialogBR),
      title: Text('Rename Map', style: AppTypography.headlineSmall),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: 'Name',
          border: OutlineInputBorder(borderRadius: AppRadii.inputBR),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Cancel', style: AppTypography.labelLarge),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text('Save', style: AppTypography.labelLarge),
        ),
      ],
    );
  }
}

class _ConfirmDialog extends StatelessWidget {
  const _ConfirmDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
  });

  final String title;
  final String message;
  final String confirmLabel;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.dialogBR),
      title: Text(title, style: AppTypography.headlineSmall),
      content: Text(message, style: AppTypography.bodyMedium),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text('Cancel', style: AppTypography.labelLarge),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(
            confirmLabel,
            style: AppTypography.labelLarge.copyWith(color: colors.error),
          ),
        ),
      ],
    );
  }
}
