import 'package:car_tracker/core/navigation/geocoding_provider.dart';
import 'package:car_tracker/core/navigation/routing_capabilities.dart';
import 'package:car_tracker/core/navigation/route_models.dart';
import 'package:car_tracker/core/navigation/routing_provider.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:car_tracker/services/navigation/maptiler_geocoding_provider.dart';
import 'package:car_tracker/services/navigation/routing_settings_service.dart';
import 'package:car_tracker/services/navigation/valhalla_routing_provider.dart';
import 'package:flutter/foundation.dart';

/// Builds the routing and search backends from settings.
///
/// One small factory rather than `if (kind == valhalla)` scattered through
/// the UI. Adding a second routing engine is a case here and nothing else,
/// and the map layer never appears in this file at all — the visible map and
/// the routing engine are unrelated choices, and this is where that stays
/// true.
class NavigationServices {
  NavigationServices({RoutingSettingsService? routing, MapSettingsService? map})
    : _routing = routing ?? RoutingSettingsService.instance,
      _map = map ?? MapSettingsService.instance;

  final RoutingSettingsService _routing;

  /// Read for one thing only: the MapTiler key, which geocoding shares with
  /// tiles. There is deliberately no second key setting for the same account.
  final MapSettingsService _map;

  RoutingProvider? _routingProvider;
  String? _routingSignature;

  GeocodingProvider? _geocodingProvider;
  String? _geocodingSignature;

  /// The routing backend for the current settings.
  ///
  /// Rebuilt when the settings change and reused otherwise, so a route
  /// request does not open a new HTTP client each time.
  RoutingProvider get routing {
    final signature =
        '${_routing.kind.name}|${_routing.endpoint}|${_routing.hasApiKey}';

    if (signature != _routingSignature || _routingProvider == null) {
      _routingProvider?.dispose();
      _routingProvider = _buildRouting();
      _routingSignature = signature;
    }

    return _routingProvider!;
  }

  /// The search backend for the current settings.
  GeocodingProvider get geocoding {
    final signature = _map.hasStoredMapTilerKey || _map.hasBuildTimeKey
        ? 'maptiler'
        : 'none';

    if (signature != _geocodingSignature || _geocodingProvider == null) {
      _geocodingProvider?.dispose();
      _geocodingProvider = MapTilerGeocodingProvider(apiKey: _mapTilerKey);
      _geocodingSignature = signature;
    }

    return _geocodingProvider!;
  }

  RoutingProvider _buildRouting() => switch (_routing.kind) {
    RoutingProviderKind.valhalla => ValhallaRoutingProvider(
      endpoint: _routing.endpoint,
      apiKey: _routing.apiKey,
    ),
    RoutingProviderKind.none => const _NoRoutingProvider(),
  };

  String get _mapTilerKey => _map.mapTilerKeyForServices;

  void dispose() {
    _routingProvider?.dispose();
    _geocodingProvider?.dispose();
    _routingProvider = null;
    _geocodingProvider = null;
  }
}

/// The provider for "no routing configured".
///
/// A real object rather than a null, so every caller can ask for capabilities
/// and get an honest empty answer instead of guarding for null and guessing.
@immutable
class _NoRoutingProvider implements RoutingProvider {
  const _NoRoutingProvider();

  @override
  RoutingCapabilities get capabilities => RoutingCapabilities.none;

  @override
  String get name => 'None';

  @override
  bool get isConfigured => false;

  @override
  Future<RouteResult> calculateRoute(RouteRequest request) =>
      throw const RoutingFailure(RoutingProblem.notConfigured);

  @override
  Future<RouteResult> calculateAlternatives(
    RouteRequest request, {
    int limit = 3,
  }) => throw const RoutingFailure(RoutingProblem.notConfigured);

  @override
  void cancel() {}

  @override
  void dispose() {}
}
