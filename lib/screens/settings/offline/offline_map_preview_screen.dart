import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:car_tracker/core/navigation/coordinate_parser.dart';
import 'package:car_tracker/core/offline/geo_bounds.dart';
import 'package:car_tracker/core/offline/offline_tile_source.dart';
import 'package:car_tracker/core/offline/offline_map_format.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/models/offline_map.dart';
import 'package:car_tracker/screens/shared/local_vector_tile_provider.dart';
import 'package:car_tracker/screens/shared/offline_tile_provider.dart';
import 'package:car_tracker/services/offline_map_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as vtr;

typedef _PreviewRequest = ({LatLng center, int zoom});

/// A fixed view of one archive at user-supplied coordinates and native zoom.
class OfflineMapPreviewScreen extends StatefulWidget {
  const OfflineMapPreviewScreen({
    super.key,
    required this.map,
    required this.service,
  });

  final OfflineMap map;
  final OfflineMapService service;

  @override
  State<OfflineMapPreviewScreen> createState() =>
      _OfflineMapPreviewScreenState();
}

class _OfflineMapPreviewScreenState extends State<OfflineMapPreviewScreen> {
  final _form = GlobalKey<FormState>();
  final _coordinates = TextEditingController();
  final _zoom = TextEditingController(text: '16');
  _PreviewRequest? _request;
  int _revision = 0;

  @override
  void dispose() {
    _coordinates.dispose();
    _zoom.dispose();
    super.dispose();
  }

  void _preview() {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _request = (
        center: CoordinateParser.parse(_coordinates.text)!,
        zoom: int.parse(_zoom.text.trim()),
      );
      _revision++;
    });
  }

  void _clearPreview(String _) {
    if (_request != null) setState(() => _request = null);
  }

  @override
  Widget build(BuildContext context) {
    final request = _request;
    return Scaffold(
      appBar: AppBar(title: const Text('Offline Preview')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                Text(
                  widget.map.name,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text('Archive zoom ${widget.map.zoomLabel}'),
                const SizedBox(height: AppSpacing.md),
                Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: _coordinates,
                        decoration: const InputDecoration(
                          labelText: 'Trailhead coordinates',
                          hintText: '30.1234, 78.1234',
                          helperText: 'Latitude, longitude',
                        ),
                        textInputAction: TextInputAction.next,
                        onChanged: _clearPreview,
                        validator: (value) =>
                            CoordinateParser.parse(value ?? '') == null
                            ? 'Enter valid latitude and longitude'
                            : null,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextFormField(
                        controller: _zoom,
                        decoration: const InputDecoration(labelText: 'Zoom'),
                        keyboardType: TextInputType.number,
                        onChanged: _clearPreview,
                        onFieldSubmitted: (_) => _preview(),
                        validator: (value) {
                          final zoom = int.tryParse(value?.trim() ?? '');
                          return zoom == null || zoom < 1 || zoom > 30
                              ? 'Enter a zoom from 1 to 30'
                              : null;
                        },
                      ),
                      const SizedBox(height: AppSpacing.md),
                      FilledButton(
                        onPressed: _preview,
                        child: const Text('Preview location'),
                      ),
                    ],
                  ),
                ),
                if (request != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final size = Size(constraints.maxWidth, 280);
                      return _ArchiveViewport(
                        key: ValueKey((
                          _revision,
                          size,
                          widget.map,
                          widget.service,
                        )),
                        map: widget.map,
                        service: widget.service,
                        request: request,
                        size: size,
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ArchiveViewport extends StatefulWidget {
  const _ArchiveViewport({
    super.key,
    required this.map,
    required this.service,
    required this.request,
    required this.size,
  });

  final OfflineMap map;
  final OfflineMapService service;
  final _PreviewRequest request;
  final Size size;

  @override
  State<_ArchiveViewport> createState() => _ArchiveViewportState();
}

typedef _ArchivePreview = ({
  String message,
  _PreviewTiles? source,
  vtr.Theme? theme,
});

class _ArchiveViewportState extends State<_ArchiveViewport> {
  static const _unavailable = (
    message: 'Preview unavailable',
    source: null,
    theme: null,
  );

  late final Future<_ArchivePreview> _result = _checkTiles();
  _PreviewTiles? _tiles;
  bool _renderFailed = false;

  @override
  void dispose() {
    _tiles?.bytes.clear();
    super.dispose();
  }

  Future<_ArchivePreview> _checkTiles() async {
    final (:center, :zoom) = widget.request;
    final map = widget.map;

    try {
      final source = await widget.service.openSource(map);
      if (!mounted) return _unavailable;
      if (source == null) {
        return (
          message: 'Could not open this archive',
          source: null,
          theme: null,
        );
      }
      final bounds = source.bounds;
      if (bounds != null && bounds.isValid && !bounds.contains(center)) {
        return (
          message: 'Location is outside the archive bounds',
          source: null,
          theme: null,
        );
      }
      if (!GeoBounds.world.contains(center)) {
        return (
          message: 'Location is outside the map projection',
          source: null,
          theme: null,
        );
      }
      if (!source.coversZoom(zoom)) {
        return (
          message:
              'Zoom $zoom is outside this archive’s range '
              '(${source.minZoom}–${source.maxZoom})',
          source: null,
          theme: null,
        );
      }

      final vector = source.content == TileContent.vector;
      final theme = vector ? map.style?.buildTheme() : null;
      if (vector && theme == null) {
        return _unavailable;
      }

      final pixel = const Epsg3857().latLngToOffset(center, zoom.toDouble());
      final view = Rect.fromCenter(
        center: pixel,
        width: widget.size.width,
        height: widget.size.height,
      );
      final tilesAtZoom = 1 << zoom;
      final visibleTiles = {
        for (
          var y = (view.top / 256).floor();
          y < (view.bottom / 256).ceil();
          y++
        )
          if (y >= 0 && y < tilesAtZoom)
            for (
              var x = (view.left / 256).floor();
              x < (view.right / 256).ceil();
              x++
            )
              (x % tilesAtZoom, y),
      };
      final tiles = _PreviewTiles(source, zoom);
      _tiles = tiles;
      var failed = false;
      final vectorReader = vtr.VectorTileReader();
      final tileFactory = theme == null
          ? null
          : vtr.TileFactory(theme, const vtr.Logger.noop());
      for (final (x, y) in visibleTiles) {
        try {
          final bytes = await source.tile(zoom, x, y);
          if (!mounted) {
            return _unavailable;
          }
          if (bytes == null || bytes.isEmpty) continue;
          if (tileFactory != null) {
            tileFactory.create(vectorReader.read(bytes));
          } else {
            final codec = await ui.instantiateImageCodec(bytes);
            try {
              final frame = await codec.getNextFrame();
              frame.image.dispose();
            } finally {
              codec.dispose();
            }
          }
          if (!mounted) return _unavailable;
          tiles.bytes[(x, y)] = bytes;
        } catch (_) {
          failed = true;
        }
        if (!mounted) return _unavailable;
      }
      final found = tiles.bytes.length;
      final message = switch (found) {
        _ when failed =>
          'Some tiles could not be read or decoded at zoom $zoom',
        0 => 'No local tiles in this view at zoom $zoom',
        _ when found < visibleTiles.length =>
          'Some local tiles are missing in this view at zoom $zoom',
        _ => 'Local tiles available in this view at zoom $zoom',
      };
      return (
        message: message,
        source: found == 0 ? null : tiles,
        theme: theme,
      );
    } catch (_) {
      return _unavailable;
    }
  }

  @override
  Widget build(BuildContext context) {
    final (:center, :zoom) = widget.request;
    return FutureBuilder<_ArchivePreview>(
      future: _result,
      builder: (context, snapshot) {
        final preview = snapshot.data;
        final source = preview?.source;
        final theme = preview?.theme;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(CoordinateParser.format(center)),
            Semantics(
              liveRegion: true,
              child: Text(
                _renderFailed
                    ? 'Some tiles could not be rendered at zoom $zoom'
                    : preview?.message ?? 'Checking local tiles…',
              ),
            ),
            if (source != null) ...[
              const SizedBox(height: AppSpacing.sm),
              SizedBox.fromSize(
                size: widget.size,
                child: FlutterMap(
                  options: MapOptions(
                    initialCenter: center,
                    initialZoom: zoom.toDouble(),
                    maxZoom: 30,
                    interactionOptions: const InteractionOptions(
                      flags: InteractiveFlag.none,
                    ),
                  ),
                  children: [
                    if (theme != null)
                      buildLocalVectorLayer(theme: theme, source: source)
                    else
                      TileLayer(
                        tileProvider: OfflineTileProvider(source),
                        minNativeZoom: zoom,
                        maxNativeZoom: zoom,
                        panBuffer: 0,
                        keepBuffer: 0,
                        errorTileCallback: (image, _, _) {
                          final coords = image.coordinates;
                          if (_renderFailed ||
                              !source.bytes.containsKey((coords.x, coords.y))) {
                            return;
                          }
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted && !_renderFailed) {
                              setState(() => _renderFailed = true);
                            }
                          });
                        },
                      ),
                    const Align(
                      alignment: Alignment.center,
                      child: Icon(Icons.add, semanticLabel: 'Trailhead'),
                    ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// A single preview's bounded tile set. Requests beyond the visible tiles
/// (such as the vector renderer's overscan) end here too.
class _PreviewTiles extends OfflineTileSource {
  _PreviewTiles(OfflineTileSource archive, this.minZoom)
    : format = archive.format,
      content = archive.content,
      tileFormat = archive.tileFormat,
      name = archive.name,
      bounds = archive.bounds;

  final bytes = <(int, int), Uint8List>{};

  @override
  final int minZoom;
  @override
  int get maxZoom => minZoom;
  @override
  final OfflineMapFormat format;
  @override
  final TileContent content;
  @override
  final String tileFormat;
  @override
  final String name;
  @override
  final GeoBounds? bounds;

  @override
  Future<Uint8List?> tile(int z, int x, int y) async =>
      z == minZoom ? bytes[(x, y)] : null;

  @override
  Future<void> close() async => bytes.clear();
}
