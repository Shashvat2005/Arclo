import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/screens/shared/offline_tile_provider.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/offline_map_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

/// The app's tile layer, wherever a map is drawn.
///
/// Every map in the app builds its tiles here, so the tile URL exists in one
/// place and a provider change reaches Home, Trip Details and the full-screen
/// map at once. Nothing above this line knows a URL or an API key.
///
/// Listens to [MapSettingsService] so switching provider in Settings redraws
/// open maps without rebuilding the screens that contain them.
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

  @override
  void initState() {
    super.initState();
    _settings.addListener(_syncSource);
    _syncSource();
  }

  @override
  void dispose() {
    _settings.removeListener(_syncSource);
    // The source itself belongs to OfflineMapService, which keeps archives
    // open across screens; closing it here would reopen it on every rebuild.
    super.dispose();
  }

  /// Opens whichever archive the current configuration needs.
  ///
  /// Deliberately fire-and-forget. A map layer must never make its host wait
  /// on a file, and an archive that will not open simply leaves [_source]
  /// null — a blank map, and nothing else in the app affected.
  Future<void> _syncSource() async {
    final wanted = _settings.sourceMode == MapSourceMode.offline
        ? _settings.offlineConfig.offlineMapId
        : (_settings.wantsFallback
              ? _settings.offlineConfig.offlineMapId
              : null);

    if (wanted == _sourceMapId) return;

    if (wanted == null) {
      if (mounted) {
        setState(() {
          _source = null;
          _sourceMapId = null;
        });
      }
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _settings,
      builder: (context, _) {
        final config = _settings.config;

        // A provider that cannot draw is not an error for the map to crash on:
        // the layer contributes nothing and the host paints the explanation
        // over it. Tracking is unaffected either way.
        if (!config.isUsable) return const SizedBox.shrink();

        final source = _source;

        if (config.isOffline) {
          // Selected offline, but the archive has not opened (yet, or at all).
          if (source == null) return const SizedBox.shrink();

          return TileLayer(
            key: ValueKey('offline-${config.offlineMapId}'),
            tileProvider: OfflineTileProvider(source),
            maxZoom: config.maxZoom,
            minZoom: config.minZoom,
          );
        }

        return TileLayer(
          // Keyed on the resolved template so flutter_map drops its tile cache
          // when the source changes instead of blending two providers.
          key: ValueKey('${config.tileUrl}|${_sourceMapId ?? ''}'),
          urlTemplate: config.tileUrl,
          userAgentPackageName: 'com.shashvat.carTracker',
          maxZoom: config.maxZoom,
          minZoom: config.minZoom,
          // Automatic: the network is tried first and the archive answers when
          // it cannot. The switch happens per tile, where the failure actually
          // is, rather than from a connectivity guess made in advance.
          tileProvider: source == null
              ? null
              : FallbackTileProvider(
                  online: NetworkTileProvider(),
                  offline: source,
                ),
        );
      },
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
