import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/screens/settings/offline/offline_maps_screen.dart';
import 'package:car_tracker/screens/saved_places/saved_places_screen.dart';
import 'package:car_tracker/screens/settings/search/settings_search_entry.dart';
import 'package:car_tracker/screens/settings/widgets/maptiler_key_dialog.dart';
import 'package:car_tracker/screens/settings/widgets/settings_section.dart';
import 'package:car_tracker/screens/settings/widgets/settings_tile.dart';
import 'package:car_tracker/screens/settings/widgets/vehicle_marker_color_dialog.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/offline_map_service.dart';
import 'package:flutter/material.dart';

/// Settings for where map tiles come from.
///
/// Nothing here touches recording. A misconfigured provider produces a blank
/// map and an explanation; the GPS pipeline never reads any of it.
class MapsSection extends StatefulWidget {
  const MapsSection({
    super.key,
    this.settings,
    this.offline,
    this.searchAnchors = const {},
  });

  /// Overridable for tests; production uses the singleton.
  final MapSettingsService? settings;
  final OfflineMapService? offline;
  final Map<SettingsSearchEntry, GlobalKey> searchAnchors;

  @override
  State<MapsSection> createState() => _MapsSectionState();
}

class _MapsSectionState extends State<MapsSection> {
  MapSettingsService get _settings =>
      widget.settings ?? MapSettingsService.instance;

  OfflineMapService get _offline =>
      widget.offline ?? OfflineMapService.instance;

  @override
  void initState() {
    super.initState();
    if (!_settings.isLoaded) _settings.load();
    // An already-loaded registry publishes synchronously. Wait until the
    // frame ends before notifying listeners on other tabs, including Home.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadOfflineMaps();
    });
  }

  /// Keeps the resolver's view of the registry current.
  ///
  /// Failing here is harmless: no offline maps simply means Automatic has
  /// nothing to fall back to, which is the state a fresh install is in.
  Future<void> _loadOfflineMaps() async {
    if (!_offline.isLoaded) await _offline.load();
    if (!mounted) return;
    _settings.setOfflineMaps(_offline.maps);
  }

  Future<void> _chooseSourceMode() async {
    final chosen = await showModalBottomSheet<MapSourceMode>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      isScrollControlled: true,
      builder: (_) => _OptionSheet(
        title: 'Map Source',
        subtitle:
            'Whether the map is fetched from the network, read from this '
            'device, or both. Recording never depends on this.',
        options: [
          for (final mode in MapSourceMode.values)
            (
              label: mode.label,
              detail: mode.description,
              isSelected: mode == _settings.sourceMode,
              value: mode,
            ),
        ],
      ),
    );

    if (chosen == null) return;
    await _settings.setSourceMode(chosen);
  }

  Future<void> _openOfflineMaps() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            OfflineMapsScreen(service: _offline, settings: _settings),
      ),
    );

    if (!mounted) return;
    _settings.setOfflineMaps(_offline.maps);
  }

  Future<void> _chooseProvider() async {
    final chosen = await showModalBottomSheet<MapProviderKind>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (_) => _OptionSheet(
        title: 'Map Provider',
        subtitle:
            'Where tiles are fetched from. Switching takes effect on every '
            'map in the app.',
        options: [
          for (final kind in MapProviderKind.values)
            (
              label: kind.label,
              detail: kind.description,
              isSelected: kind == _settings.kind,
              value: kind,
            ),
        ],
      ),
    );

    if (chosen == null) return;
    await _settings.setKind(chosen);
  }

  Future<void> _chooseStyle() async {
    // Read off the resolved configuration rather than a list held here, so a
    // style added to the provider layer appears without touching this widget,
    // and a provider that cannot draw a style never offers it.
    final available = _settings.config.supportedStyles;

    final chosen = await showModalBottomSheet<MapStyle>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      isScrollControlled: true,
      builder: (_) => _OptionSheet(
        title: 'Map Style',
        subtitle:
            'The look of the ${_settings.kind.label} surface. Separate from '
            'the app’s own light and dark theme.',
        options: [
          for (final style in available)
            (
              label: style.label,
              detail: style.description,
              isSelected: style == _settings.style,
              value: style,
            ),
        ],
      ),
    );

    if (chosen == null) return;
    await _settings.setStyle(chosen);
  }

  Future<void> _editMapTilerKey() => showMapTilerKeyDialog(context, _settings);

  Future<void> _editVehicleMarkerColor() async {
    final selected = await showDialog<VehicleMarkerColorChoice>(
      context: context,
      builder: (_) =>
          VehicleMarkerColorDialog(initialColor: _settings.vehicleMarkerColor),
    );
    if (!mounted || selected == null) return;
    await _settings.setVehicleMarkerColor(selected.color);
  }

  Future<void> _editCustomProvider() async {
    final updated = await showModalBottomSheet<CustomProviderSettings>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      isScrollControlled: true,
      builder: (_) => _CustomProviderSheet(initial: _settings.custom),
    );

    if (updated == null) return;
    await _settings.setCustom(updated);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _settings,
      builder: (context, _) {
        final config = _settings.config;
        final kind = _settings.kind;
        final colors = AppColors.of(context);
        final markerColor =
            _settings.vehicleMarkerColor ??
            (config.surface == null
                    ? MapControlPalette.forTheme(Theme.of(context).brightness)
                    : MapControlPalette.forSurface(config.surface!))
                .vehicleMarkerColor;
        final markerMode = _settings.vehicleMarkerColor == null
            ? 'Automatic'
            : 'Custom';

        return SettingsSection(
          title: 'Maps',
          children: [
            SettingsTile(
              key: widget.searchAnchors[SettingsSearchEntry.mapSource],
              icon: Icons.cloud_sync_outlined,
              iconColor: colors.success,
              title: 'Map Source',
              subtitle: _sourceSubtitle(),
              trailing: _Value(text: _settings.sourceMode.label),
              onTap: _chooseSourceMode,
            ),

            SettingsTile(
              key: widget.searchAnchors[SettingsSearchEntry.provider],
              icon: Icons.layers_outlined,
              title: 'Provider',
              subtitle: config.isUsable
                  ? 'Tiles are loading from ${config.name}'
                  : config.problem!.message,
              trailing: _Value(text: kind.label),
              onTap: _chooseProvider,
            ),

            // Only offered where there is something to choose between. A
            // provider that serves one look gets no row rather than a picker
            // with a single entry in it.
            if (config.hasStyleChoice)
              SettingsTile(
                key: widget.searchAnchors[SettingsSearchEntry.mapStyle],
                icon: Icons.palette_outlined,
                iconColor: markerColor,
                title: 'Map Style',
                subtitle: _settings.style.description,
                trailing: _Value(text: _settings.style.label),
                onTap: _chooseStyle,
              ),

            SettingsTile(
              key: widget.searchAnchors[SettingsSearchEntry.markerColor],
              icon: Icons.navigation_outlined,
              iconColor: markerColor,
              title: 'Vehicle Marker Color',
              subtitle: 'Choose the color of your position on the map',
              semanticValue: markerMode,
              trailing: _Value(text: markerMode),
              onTap: _editVehicleMarkerColor,
            ),

            if (kind.requiresApiKey)
              SettingsTile(
                key: widget.searchAnchors[SettingsSearchEntry.mapTilerKey],
                icon: Icons.key_outlined,
                iconColor:
                    _settings.hasStoredMapTilerKey || _settings.hasBuildTimeKey
                    ? colors.success
                    : colors.warning,
                title: 'MapTiler API Key',
                subtitle: _keySubtitle(),
                trailing: _Value(
                  text: _settings.hasStoredMapTilerKey ? 'Set' : 'Not set',
                ),
                onTap: _editMapTilerKey,
              ),

            if (kind == MapProviderKind.custom)
              SettingsTile(
                key: widget.searchAnchors[SettingsSearchEntry.customProvider],
                icon: Icons.link_rounded,
                title: 'Custom Provider',
                subtitle: _settings.custom.isConfigured
                    ? _settings.custom.tileUrl
                    : 'Not configured',
                trailing: _Value(
                  text: _settings.custom.isConfigured ? 'Edit' : 'Set up',
                ),
                onTap: _editCustomProvider,
              ),
            SettingsTile(
              key: widget.searchAnchors[SettingsSearchEntry.savedPlaces],
              icon: Icons.star_outline_rounded,
              iconColor: colors.warning,
              title: 'Saved Places',
              subtitle: 'Manage collections and map pin visibility',
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const SavedPlacesScreen()),
              ),
            ),
            SettingsTile(
              key: widget.searchAnchors[SettingsSearchEntry.offlineMaps],
              icon: Icons.download_for_offline_outlined,
              iconColor: colors.success,
              title: 'Offline Maps',
              subtitle: _offlineSubtitle(),
              trailing: _Value(
                text: _offline.maps.isEmpty
                    ? 'None'
                    : '${_offline.maps.length}',
              ),
              onTap: _openOfflineMaps,
            ),
          ],
        );
      },
    );
  }

  String _sourceSubtitle() {
    return switch (_settings.sourceMode) {
      MapSourceMode.automatic =>
        _settings.hasOfflineMaps
            ? 'Your offline maps where they reach, online everywhere else'
            : 'Online. Import an offline map to keep working without a signal.',
      MapSourceMode.online => 'Network only. No map without a connection.',
      MapSourceMode.offline => 'This device only. Never uses data.',
    };
  }

  String _offlineSubtitle() {
    if (_offline.maps.isEmpty) {
      return 'Import an MBTiles or PMTiles archive to use maps offline';
    }
    return '${_offline.totalSizeLabel} stored on this device';
  }

  String _keySubtitle() {
    if (_settings.hasStoredMapTilerKey) return 'Stored on this device';
    if (_settings.hasBuildTimeKey) return 'Provided by this build';
    return 'Required before MapTiler can draw tiles';
  }
}

/// The current setting, shown at the end of a row.
class _Value extends StatelessWidget {
  const _Value({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 140),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.labelMedium.copyWith(
              color: colors.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Icon(
          Icons.chevron_right_rounded,
          size: AppSpacing.iconSm,
          color: colors.textTertiary,
        ),
      ],
    );
  }
}

typedef _Option<T> = ({String label, String? detail, bool isSelected, T value});

/// A list of mutually exclusive choices, in the app's sheet language.
class _OptionSheet<T> extends StatelessWidget {
  const _OptionSheet({
    required this.title,
    required this.subtitle,
    required this.options,
  });

  final String title;
  final String subtitle;
  final List<_Option<T>> options;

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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(
                      top: AppSpacing.buttonCardGap,
                    ),
                    decoration: BoxDecoration(
                      color: colors.borderStrong,
                      borderRadius: BorderRadius.circular(AppRadii.sheetHandle),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.md,
                    AppSpacing.lg,
                    AppSpacing.tight,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          title,
                          style: AppTypography.headlineMedium.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        subtitle,
                        style: AppTypography.bodySmall.copyWith(
                          color: colors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                for (final option in options)
                  _OptionRow(
                    label: option.label,
                    detail: option.detail,
                    isSelected: option.isSelected,
                    onTap: () => Navigator.pop(context, option.value),
                  ),
                const SizedBox(height: AppSpacing.md),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.label,
    required this.detail,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final String? detail;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Semantics(
      button: true,
      selected: isSelected,
      inMutuallyExclusiveGroup: true,
      label: detail == null ? label : '$label. $detail',
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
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
                        if (detail != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            detail!,
                            style: AppTypography.bodySmall.copyWith(
                              color: colors.textTertiary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (isSelected) ...[
                    const SizedBox(width: AppSpacing.buttonCardGap),
                    Icon(
                      Icons.check_rounded,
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

/// The custom XYZ provider form.
///
/// Validates before it will save: a template the map cannot fetch fails one
/// tile at a time on a screen the user is looking at, long after they left
/// this form, so it is rejected here where the mistake is still obvious.
class _CustomProviderSheet extends StatefulWidget {
  const _CustomProviderSheet({required this.initial});

  final CustomProviderSettings initial;

  @override
  State<_CustomProviderSheet> createState() => _CustomProviderSheetState();
}

class _CustomProviderSheetState extends State<_CustomProviderSheet> {
  late final TextEditingController _url = TextEditingController(
    text: widget.initial.tileUrl,
  );
  late final TextEditingController _name = TextEditingController(
    text: widget.initial.name,
  );
  late final TextEditingController _attribution = TextEditingController(
    text: widget.initial.attribution,
  );
  final TextEditingController _key = TextEditingController();

  bool _obscureKey = true;
  String? _urlError;

  @override
  void dispose() {
    _url.dispose();
    _name.dispose();
    _attribution.dispose();
    _key.dispose();
    super.dispose();
  }

  void _save() {
    final url = _url.text.trim();
    final problem = MapProviders.tileUrlProblem(url);

    if (problem != null) {
      setState(() {
        _urlError = problem == MapProviderProblem.missingTileUrl
            ? 'A tile URL is required.'
            : 'Use an http or https address containing {z}, {x} and {y}.';
      });
      return;
    }

    Navigator.pop(
      context,
      widget.initial.copyWith(
        tileUrl: url,
        name: _name.text.trim(),
        attribution: _attribution.text.trim(),
        // An untouched field keeps the stored key rather than clearing it.
        apiKey: _key.text.trim().isEmpty
            ? widget.initial.apiKey
            : _key.text.trim(),
      ),
    );
  }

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
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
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
                        borderRadius: BorderRadius.circular(
                          AppRadii.sheetHandle,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Semantics(
                    header: true,
                    child: Text(
                      'Custom Provider',
                      style: AppTypography.headlineMedium.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Any XYZ raster tile server. Some need a key, many do not.',
                    style: AppTypography.bodySmall.copyWith(
                      color: colors.textTertiary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  TextField(
                    controller: _url,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: 'Tile URL',
                      hintText: 'https://tiles.example.com/{z}/{x}/{y}.png',
                      errorText: _urlError,
                      border: const OutlineInputBorder(
                        borderRadius: AppRadii.inputBR,
                      ),
                    ),
                    onChanged: (_) {
                      if (_urlError != null) setState(() => _urlError = null);
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _key,
                    obscureText: _obscureKey,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: widget.initial.apiKey.isEmpty
                          ? 'API key (optional)'
                          : 'Replace API key (optional)',
                      border: const OutlineInputBorder(
                        borderRadius: AppRadii.inputBR,
                      ),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureKey
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: AppSpacing.iconSm,
                        ),
                        tooltip: _obscureKey ? 'Show key' : 'Hide key',
                        onPressed: () =>
                            setState(() => _obscureKey = !_obscureKey),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _name,
                    decoration: const InputDecoration(
                      labelText: 'Name (optional)',
                      border: OutlineInputBorder(
                        borderRadius: AppRadii.inputBR,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _attribution,
                    decoration: const InputDecoration(
                      labelText: 'Attribution (optional)',
                      helperText: 'Most tile services require credit.',
                      border: OutlineInputBorder(
                        borderRadius: AppRadii.inputBR,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    children: [
                      Expanded(
                        child: SpringButton(
                          onPressed: () => Navigator.pop(context),
                          label: 'Cancel',
                          variant: SpringButtonVariant.secondary,
                          fullWidth: true,
                          hapticType: HapticType.lightImpact,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.buttonCardGap),
                      Expanded(
                        child: SpringButton(
                          onPressed: _save,
                          label: 'Save',
                          fullWidth: true,
                          hapticType: HapticType.mediumImpact,
                        ),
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
}
