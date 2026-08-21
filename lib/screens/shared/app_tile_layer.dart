import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/screens/shared/local_vector_tile_provider.dart';
import 'package:car_tracker/screens/shared/offline_tile_provider.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/offline_map_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as vtr;

/// The app's tile layer, wherever a map is drawn.
///
/// Every map in the app builds its tiles here, so the tile URL exists in one
/// place and a provider change reaches Home, Trip Details and the full-screen
/// map at once. Nothing above this line knows a URL or an API key.
///
/// Listens to [MapSettingsService] so switching provider in Settings redraws
/// open maps without rebuilding the screens that contain them.
///
/// Two renderers sit behind this one widget: a `TileLayer` for pictures, and
/// `vector_map_tiles`' `VectorTileLayer` for geometry. Both are ordinary
/// children of `FlutterMap`, so flutter_map keeps the camera, gestures,
/// rotation, markers, polylines and stop pins in every case. Nothing above
/// this line — Home, Trip Details, the orientation controller — learns that
/// vector maps exist.
class AppTileLayer extends StatefulWidget {
  const AppTileLayer({super.key, this.settings, this.offline});

  /// Overridable for tests; production uses the singletons.
  final MapSettingsService? settings;
  final OfflineMapService? offline;

  @override
  State<AppTileLayer> createState() => _AppTileLayerState();
}

class _AppTileLayerState extends State<AppTileLayer> {
  MapSettingsService get _settings =>
      widget.settings ?? MapSettingsService.instance;

  OfflineMapService get _offline =>
      widget.offline ?? OfflineMapService.instance;

  /// The archive currently open for drawing, and which map it is.
  OfflineTileSource? _source;
  int? _sourceMapId;

  /// The provider handed to `TileLayer`, kept across rebuilds.
  ///
  /// Memoised rather than constructed in `build`, because a
  /// [NetworkTileProvider] owns an HTTP client and flutter_map disposes only
  /// the provider it was handed — never the ones a rebuild replaced under it.
  /// A fresh one per frame leaked a client per frame.
  ///
  /// Disposal belongs to flutter_map: the `TileLayer` is keyed on
  /// [_providerKey], so a new provider always means a new element, and the
  /// old one is disposed with the layer that was using it.
  TileProvider? _provider;
  String? _providerKey;

  /// The parsed style, held rather than re-read every frame.
  vtr.Theme? _theme;
  String? _themeStyleId;

  @override
  void initState() {
    super.initState();
    _settings.addListener(_onSettingsChanged);
    _syncSource();
  }

  @override
  void dispose() {
    _settings.removeListener(_onSettingsChanged);
    // Neither the provider nor the source is ours to close: flutter_map
    // disposes the provider with its own layer, and the archive belongs to
    // OfflineMapService, which keeps it open across screens.
    super.dispose();
  }

  void _onSettingsChanged() {
    _syncSource();
    if (mounted) setState(() {});
  }

  /// Opens whichever archive the current configuration needs.
  ///
  /// Deliberately fire-and-forget. A map layer must never make its host wait
  /// on a file, and an archive that will not open simply leaves [_source]
  /// null — a blank map, and nothing else in the app affected.
  Future<void> _syncSource() async {
    final config = _settings.config;
    final wanted = config.isOffline ? config.offlineMapId : null;

    if (wanted == _sourceMapId) return;

    if (wanted == null) {
      if (!mounted) return;
      setState(() {
        _source = null;
        _sourceMapId = null;
      });
      return;
    }

    final map = _offline.maps.where((m) => m.id == wanted).firstOrNull;
    if (map == null) return;

    final source = await _offline.openSource(map);
    if (!mounted) return;

    setState(() {
      _source = source;
      _sourceMapId = source == null ? null : wanted;
    });
  }

  /// The tile provider for [config], rebuilt only when the answer changes.
  TileProvider? _providerFor(MapProviderConfig config) {
    final source = _source;

    final key = config.isOffline
        ? 'offline:$_sourceMapId:${_settings.offlineHasNetworkFallback}'
        : 'online:${config.tileUrl}';

    if (key == _providerKey) return _provider;

    final replacement = config.isOffline
        ? (source == null
              ? null
              : (_settings.offlineHasNetworkFallback
                    ? OfflineTileProvider.withNetworkFallback(source)
                    : OfflineTileProvider(source)))
        : NetworkTileProvider();

    if (replacement == null) return null;

    _provider = replacement;
    _providerKey = key;

    return replacement;
  }

  /// The vector basemap for [config].
  ///
  /// The renderer draws the basemap and nothing else: flutter_map still owns
  /// the camera and still paints the route, the vehicle marker and the stop
  /// pins on top, in that order, because this is just another child in the
  /// same list.
  Widget _vectorLayer(MapProviderConfig config, OfflineTileSource source) {
    final sheet = config.styleSheet!;

    if (_themeStyleId != sheet.id) {
      _theme = sheet.buildTheme();
      _themeStyleId = sheet.id;
    }
    final theme = _theme!;

    final provider = LocalVectorTileProvider(source);

    return VectorTileLayer(
      key: ValueKey('vector-${config.offlineMapId}-${sheet.id}'),
      theme: theme,
      // The style names the sources it expects; the archive is the only one
      // there is, so it answers to all of them. A style whose source id did
      // not match would otherwise assert at construction.
      tileProviders: TileProviders({
        for (final name in theme.tileSources) name: provider,
      }),
      // Off. It writes decoded tiles to a second file on disk, which for an
      // archive already on this device is the same bytes stored twice.
      fileCacheMaximumSizeInBytes: 0,
      // Parsing and rendering geometry is real work; keeping it off the UI
      // isolate is what stops a pan from stuttering.
      concurrency: 4,
    );
  }

  @override
  Widget build(BuildContext context) {
    final config = _settings.config;

    // A provider that cannot draw is not an error for the map to crash on:
    // the layer contributes nothing and the host paints the explanation over
    // it. Tracking is unaffected either way.
    if (!config.isUsable) return const SizedBox.shrink();

    // Selected offline, but the archive has not opened (yet, or at all).
    if (config.isOffline && _source == null) return const SizedBox.shrink();

    // Geometry rather than pictures: a different renderer, the same map.
    if (config.isVector && config.styleSheet != null) {
      return _vectorLayer(config, _source!);
    }

    final provider = _providerFor(config);
    if (provider == null) return const SizedBox.shrink();

    return TileLayer(
      // Keyed on the resolved source so flutter_map drops its tile cache when
      // it changes instead of blending two providers.
      key: ValueKey(_providerKey),
      // Empty for an archive, which is read by coordinate rather than
      // fetched; flutter_map only consults it through the tile provider, and
      // ours never asks.
      urlTemplate: config.isOffline ? null : config.tileUrl,
      userAgentPackageName: 'com.shashvat.carTracker',
      tileProvider: provider,
      // Native rather than display limits. `maxZoom` hides the layer entirely
      // past its value, which for an archive that stops at z14 is a blank
      // screen the moment the user zooms in one more step; the native limits
      // scale the deepest available tile instead, or in Automatic hand those
      // zoom levels to the network.
      minNativeZoom: _settings.minNativeZoom.round(),
      maxNativeZoom: _settings.maxNativeZoom.round(),
    );
  }
}

/// Explains why the map is blank, without getting in the way.
///
/// Deliberately small and non-modal. A map that cannot draw is a nuisance; a
/// recording that stopped because of it would be a lost trip, and the two are
/// completely independent — the GPS pipeline never consults this.
class MapProviderNotice extends StatelessWidget {
  const MapProviderNotice({super.key, this.settings, this.onConfigure});

  final MapSettingsService? settings;

  /// Opens Settings, when the host has somewhere to send the user.
  final VoidCallback? onConfigure;

  @override
  Widget build(BuildContext context) {
    final service = settings ?? MapSettingsService.instance;

    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final config = service.config;
        if (config.isUsable) return const SizedBox.shrink();

        final colors = AppColors.of(context);

        return Center(
          child: Container(
            margin: const EdgeInsets.all(AppSpacing.lg),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.buttonCardGap,
            ),
            decoration: BoxDecoration(
              color: colors.surfaceBase.withValues(alpha: 0.94),
              borderRadius: AppRadii.cardBR,
              border: Border.all(color: colors.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.layers_outlined,
                  size: AppSpacing.iconLg,
                  color: colors.textTertiary,
                ),
                const SizedBox(height: AppSpacing.tight),
                Text(
                  'Map unavailable',
                  style: AppTypography.labelLarge.copyWith(
                    color: colors.textPrimary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 2),
                Text(
                  // The problem text never contains the key or the URL.
                  config.problem?.message ?? 'No map provider is configured.',
                  style: AppTypography.bodySmall.copyWith(
                    color: colors.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),
                Text(
                  'Recording is unaffected.',
                  style: AppTypography.bodySmall.copyWith(
                    color: colors.textTertiary,
                  ),
                  textAlign: TextAlign.center,
                ),
                if (onConfigure != null) ...[
                  const SizedBox(height: AppSpacing.tight),
                  TextButton(
                    onPressed: onConfigure,
                    child: Text(
                      'Open Map Settings',
                      style: AppTypography.labelMedium.copyWith(
                        color: colors.brand,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The attribution the current provider requires, if any.
class MapAttribution extends StatelessWidget {
  const MapAttribution({super.key, this.settings});

  final MapSettingsService? settings;

  @override
  Widget build(BuildContext context) {
    final service = settings ?? MapSettingsService.instance;

    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final config = service.config;
        if (!config.isUsable || config.attribution.isEmpty) {
          return const SizedBox.shrink();
        }

        final colors = AppColors.of(context);

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: colors.surfaceBase.withValues(alpha: 0.7),
            borderRadius: AppRadii.smBR,
          ),
          child: Text(
            config.attribution,
            style: AppTypography.labelSmall.copyWith(
              fontSize: 9,
              color: colors.textTertiary,
            ),
          ),
        );
      },
    );
  }
}
