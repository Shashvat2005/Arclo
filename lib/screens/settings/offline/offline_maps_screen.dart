import 'dart:io';

import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:car_tracker/core/offline/vector/map_style_sheet.dart';
import 'package:file_picker/file_picker.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/offline_map.dart';
import 'package:car_tracker/screens/settings/offline/import_map_sheet.dart';
import 'package:car_tracker/screens/settings/offline/offline_map_preview_screen.dart';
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

  void _preview(OfflineMap map) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => OfflineMapPreviewScreen(map: map, service: _service),
      ),
    );
  }

  Future<void> _use(OfflineMap map) async {
    await _settings.setPreferredOfflineMap(map.id);
    _settings.setOfflineMaps(_service.maps);
    if (!mounted) return;

    _announce('${map.name} is now the offline map');
  }

  /// Hands the choice back to the coverage rule.
  Future<void> _useAutomatic() async {
    await _settings.setPreferredOfflineMap(null);
    _settings.setOfflineMaps(_service.maps);
    if (!mounted) return;

    _announce('Offline maps are now chosen automatically');
  }

  /// Chooses the style a vector archive is drawn with.
  ///
  /// Only offered for vector archives: a raster archive carries its own
  /// appearance, and a style row against one would be a control that does
  /// nothing.
  Future<void> _chooseStyle(OfflineMap map) async {
    final bundled = BundledStyles.forSchema(map.schema);

    final chosen = await showModalBottomSheet<_StyleChoice>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      isScrollControlled: true,
      builder: (_) => _StyleSheet(map: map, bundled: bundled),
    );

    if (chosen == null || map.id == null || !mounted) return;

    if (chosen.importCustom) {
      await _importStyle(map);
      return;
    }

    await _service.setStyle(map.id!, styleId: chosen.styleId);
    if (!mounted) return;

    _settings.setOfflineMaps(_service.maps);
    _announce('${map.name} now uses ${chosen.label}');
  }

  /// Reads a style.json the user supplies, and refuses one that would draw an
  /// empty map.
  Future<void> _importStyle(OfflineMap map) async {
    final String? path;
    try {
      final file = await FilePicker.pickFile(dialogTitle: 'Choose a style');
      path = file?.path;
    } catch (e) {
      debugPrint('Style picker failed: $e');
      return;
    }

    if (path == null || map.id == null) return;

    final String styleJson;
    try {
      styleJson = await File(path).readAsString();
    } catch (_) {
      if (mounted) _announce('That style file could not be read.');
      return;
    }

    final (sheet, problem) = MapStyleSheet.fromJson(
      styleJson,
      id: 'custom-${map.id}',
    );

    if (sheet == null) {
      if (mounted) _announce(problem!.message);
      return;
    }

    // Checked against this archive's own layer names, read from the file
    // rather than assumed. A valid style whose layers the archive does not
    // contain is the silent failure worth catching here rather than on a
    // blank map later.
    final archive = await _service.openSource(map);
    final layers = archive?.vectorLayers ?? const <String>{};

    final mismatch = sheet.problemFor(map.schema, layers);
    if (mismatch != null) {
      if (mounted) _announce(mismatch.message);
      return;
    }

    await _service.setStyle(map.id!, styleJson: styleJson);
    if (!mounted) return;

    _settings.setOfflineMaps(_service.maps);
    _announce('${map.name} now uses your style');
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

    try {
      await _service.delete(map.id!);
    } on OfflineMapException catch (e) {
      // The archive is still on disk, so the row is still there and the
      // storage figure is still right. Saying "deleted" here would be the
      // one outcome the user could not recover from.
      if (!mounted) return;
      _settings.setOfflineMaps(_service.maps);
      _announce(e.problem.message);
      return;
    }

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

    final failed = await _service.deleteAllReportingFailures();
    if (!mounted) return;

    _settings.setOfflineMaps(_service.maps);
    if (failed > 0) {
      _announce(
        failed == 1
            ? '1 map could not be removed from storage.'
            : '$failed maps could not be removed from storage.',
      );
    }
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
        // Both: the registry owns the maps, the settings own which one is
        // pinned, and a tap on one row changes a row in the other section.
        listenable: Listenable.merge([_service, _settings]),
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
                SettingsSection(
                  title: 'Which map to use',
                  children: [
                    _AutomaticRow(
                      isActive: _settings.preferredOfflineMapId == null,
                      chosen: _settings.activeOfflineMap,
                      onTap: _useAutomatic,
                    ),
                  ],
                ),

                if (downloaded.isNotEmpty)
                  _MapGroup(
                    title: 'Downloaded',
                    maps: downloaded,
                    activeId: _settings.preferredOfflineMapId,
                    onUse: _use,
                    onPreview: _preview,
                    onRename: _rename,
                    onDelete: _delete,
                    onChooseStyle: _chooseStyle,
                  ),
                if (imported.isNotEmpty)
                  _MapGroup(
                    title: 'Imported',
                    maps: imported,
                    activeId: _settings.preferredOfflineMapId,
                    onUse: _use,
                    onPreview: _preview,
                    onRename: _rename,
                    onDelete: _delete,
                    onChooseStyle: _chooseStyle,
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
    required this.onPreview,
    required this.onRename,
    required this.onDelete,
    required this.onChooseStyle,
  });

  final String title;
  final List<OfflineMap> maps;
  final int? activeId;
  final ValueChanged<OfflineMap> onUse;
  final ValueChanged<OfflineMap> onPreview;
  final ValueChanged<OfflineMap> onRename;
  final ValueChanged<OfflineMap> onDelete;
  final ValueChanged<OfflineMap> onChooseStyle;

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
            onPreview: () => onPreview(map),
            onRename: () => onRename(map),
            onDelete: () => onDelete(map),
            onChooseStyle: () => onChooseStyle(map),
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
    required this.onPreview,
    required this.onRename,
    required this.onDelete,
    required this.onChooseStyle,
  });

  final OfflineMap map;
  final bool isActive;
  final VoidCallback onUse;
  final VoidCallback onPreview;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final VoidCallback onChooseStyle;

  /// Format, size, zoom and coverage on one line.
  ///
  /// The zoom range is the part that decides whether a map is any use where
  /// the user is going, so it belongs on the row rather than two taps away.
  static String _describe(OfflineMap map) {
    final parts = <String>[
      map.format.label,
      // The single most important fact about an archive after its format:
      // pictures and geometry are drawn by different renderers and fail in
      // different ways.
      map.content.label,
      map.sizeLabel,
    ];

    if (map.minZoom != null && map.maxZoom != null) {
      parts.add('Zoom ${map.zoomLabel}');
    }

    // Which schema a vector archive uses decides which styles can draw it,
    // so it belongs on the card next to the format rather than two taps away
    // in the style picker.
    if (map.isVector) parts.add(map.schema.label);

    parts.add(map.bounds?.summary ?? 'Coverage not declared');

    return parts.join(' · ');
  }

  /// The status line, which for a vector archive includes its style.
  static String _statusLine(OfflineMap map, bool isActive) {
    if (!map.status.isUsable) return map.status.message;
    if (map.needsStyle) return 'Needs a style before it can be drawn';

    final style = map.style;
    final suffix = style == null ? '' : ' · ${style.label}';

    return '${isActive ? 'In use' : map.status.label}$suffix';
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final broken = !map.status.isUsable;

    return Semantics(
      button: true,
      label: '${map.name}. ${_describe(map)}. ${_statusLine(map, isActive)}',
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
                    broken
                        ? Icons.error_outline_rounded
                        : (map.needsStyle
                              ? Icons.palette_outlined
                              : Icons.map_outlined),
                    size: AppSpacing.iconMd,
                    color: broken
                        ? colors.error
                        : (map.needsStyle ? colors.warning : colors.brand),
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
                          _describe(map),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.bodySmall.copyWith(
                            color: colors.textTertiary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _statusLine(map, isActive),
                          maxLines: 2,
                          style: AppTypography.labelSmall.copyWith(
                            color: broken
                                ? colors.error
                                : (map.needsStyle
                                      ? colors.warning
                                      : colors.success),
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
        onChooseStyle: map.isVector
            ? () {
                Navigator.pop(sheetContext);
                onChooseStyle();
              }
            : null,
        onUse: () {
          Navigator.pop(sheetContext);
          onUse();
        },
        onPreview: () {
          Navigator.pop(sheetContext);
          onPreview();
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

/// What the style picker returned.
typedef _StyleChoice = ({String? styleId, String label, bool importCustom});

/// Picks the style a vector archive is drawn with.
///
/// A vector archive is geometry with no appearance of its own, so this is not
/// a cosmetic preference the way a raster provider's style is — without one
/// there is nothing to draw at all.
class _StyleSheet extends StatelessWidget {
  const _StyleSheet({required this.map, required this.bundled});

  final OfflineMap map;
  final List<MapStyleSheet> bundled;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final current = map.style;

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
                    'Map Style',
                    style: AppTypography.headlineMedium.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  bundled.isEmpty
                      ? 'This archive uses layer names no bundled style '
                            'knows, so it needs a style written for it.'
                      : 'How this ${map.schema.label} archive is drawn. '
                            'Separate from the app’s own light and dark '
                            'theme.',
                  style: AppTypography.bodySmall.copyWith(
                    color: colors.textTertiary,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                for (final style in bundled)
                  _StyleOption(
                    label: style.label,
                    detail: '${style.schema.label} · ${style.surface.name}',
                    isSelected: current?.id == style.id,
                    onTap: () => Navigator.pop(context, (
                      styleId: style.id,
                      label: style.label,
                      importCustom: false,
                    )),
                  ),

                _StyleOption(
                  label: 'Use my own style…',
                  detail: 'A Mapbox or MapLibre style.json from Files',
                  isSelected: map.styleJson != null,
                  onTap: () => Navigator.pop(context, (
                    styleId: null,
                    label: 'your style',
                    importCustom: true,
                  )),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StyleOption extends StatelessWidget {
  const _StyleOption({
    required this.label,
    required this.detail,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final String detail;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Semantics(
      button: true,
      selected: isSelected,
      inMutuallyExclusiveGroup: true,
      label: '$label. $detail',
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppSpacing.buttonCardGap,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          style: AppTypography.labelLarge.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          detail,
                          style: AppTypography.bodySmall.copyWith(
                            color: colors.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isSelected)
                    Icon(
                      Icons.check_rounded,
                      size: AppSpacing.iconSm,
                      color: colors.brand,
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

/// Hands the choice back to the coverage rule.
///
/// Worth its own row rather than a hidden "deselect" gesture: once a map is
/// pinned it is never silently swapped, so without this the user who picked
/// Dubai would find no map at all on a drive to Salalah and nothing obvious
/// to undo.
class _AutomaticRow extends StatelessWidget {
  const _AutomaticRow({
    required this.isActive,
    required this.chosen,
    required this.onTap,
  });

  final bool isActive;
  final OfflineMap? chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    final detail = !isActive
        ? 'Pick the best map for wherever you are'
        : (chosen == null
              ? 'No imported map covers where you are right now'
              : 'Currently using ${chosen!.name}');

    return Semantics(
      button: true,
      selected: isActive,
      inMutuallyExclusiveGroup: true,
      label: 'Choose automatically. $detail',
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.buttonCardGap,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.auto_awesome_outlined,
                    size: AppSpacing.iconMd,
                    color: colors.brand,
                  ),
                  const SizedBox(width: AppSpacing.buttonCardGap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Choose Automatically',
                          style: AppTypography.labelLarge.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          detail,
                          maxLines: 2,
                          style: AppTypography.bodySmall.copyWith(
                            color: colors.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isActive) ...[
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
}

class _ActionSheet extends StatelessWidget {
  const _ActionSheet({
    required this.map,
    required this.canUse,
    required this.onUse,
    required this.onPreview,
    required this.onRename,
    required this.onDelete,
    this.onChooseStyle,
  });

  final OfflineMap map;
  final bool canUse;
  final VoidCallback onUse;
  final VoidCallback onPreview;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  /// Null for a raster archive, which carries its own appearance.
  final VoidCallback? onChooseStyle;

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
                _Detail(label: 'Tiles', value: map.content.label),
                if (map.isVector) ...[
                  _Detail(label: 'Schema', value: map.schema.label),
                  _Detail(
                    label: 'Style',
                    value: map.style?.label ?? 'None yet',
                  ),
                  _Detail(label: 'Renderer', value: 'Vector'),
                ] else
                  _Detail(label: 'Renderer', value: 'Raster tiles'),
                _Detail(label: 'Type', value: map.format.kind.label),
                _Detail(label: 'Size', value: map.sizeLabel),
                _Detail(label: 'Zoom', value: map.zoomLabel),
                if (map.tileFormat != null)
                  _Detail(label: 'Tiles', value: map.tileFormat!.toUpperCase()),
                _Detail(
                  label: 'Coverage',
                  value: map.bounds?.summary ?? 'Not declared',
                ),
                if (map.bounds != null)
                  _Detail(label: 'Bounds', value: map.bounds!.describe()),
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
                  onPressed: onPreview,
                  label: 'Offline Preview',
                  variant: SpringButtonVariant.secondary,
                  fullWidth: true,
                ),
                if (onChooseStyle != null) ...[
                  const SizedBox(height: AppSpacing.tight),
                  SpringButton(
                    onPressed: onChooseStyle!,
                    label: map.needsStyle ? 'Add a Style' : 'Map Style',
                    variant: SpringButtonVariant.secondary,
                    fullWidth: true,
                  ),
                ],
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
