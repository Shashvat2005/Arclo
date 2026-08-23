import 'package:car_tracker/core/navigation/route_preferences.dart';
import 'package:car_tracker/core/navigation/routing_capabilities.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:flutter/foundation.dart';

/// The routing backends the app knows how to talk to.
///
/// Deliberately its own list, unrelated to [MapProviderKind]. The map is what
/// you look at; routing is what you follow. Someone can draw an offline
/// PMTiles archive and route through a server, or draw MapTiler and route
/// through their own Valhalla — and neither combination is a special case.
enum RoutingProviderKind {
  /// No routing. Navigation mode still shows the map and still records.
  none,

  /// A Valhalla server, self-hosted or otherwise.
  valhalla;

  String get label => switch (this) {
    RoutingProviderKind.none => 'None',
    RoutingProviderKind.valhalla => 'Valhalla',
  };

  String get description => switch (this) {
    RoutingProviderKind.none =>
      'No route planning. The map, tracking and stop detection all still work.',
    RoutingProviderKind.valhalla =>
      'An open-source routing engine. Point this at your own server or one '
          'you have permission to use.',
  };

  bool get requiresEndpoint => this == RoutingProviderKind.valhalla;

  static RoutingProviderKind fromName(String? name) =>
      RoutingProviderKind.values.firstWhere(
        (kind) => kind.name == name,
        // Nothing configured is the honest default. Silently pointing a fresh
        // install at somebody else's server would put this app's traffic on
        // a service that never agreed to carry it.
        orElse: () => RoutingProviderKind.none,
      );
}

/// Where routing comes from, and how the user wants to be routed.
///
/// Cached after the first read so the navigation UI can build a frame without
/// awaiting SQLite, matching how map and tracking settings work.
class RoutingSettingsService extends ChangeNotifier {
  RoutingSettingsService._(this._store);

  static final RoutingSettingsService instance = RoutingSettingsService._(
    const DatabaseSettingsStore(),
  );

  @visibleForTesting
  factory RoutingSettingsService.withStore(SettingsStore store) =>
      RoutingSettingsService._(store);

  final SettingsStore _store;

  static const String providerKey = 'routing_provider';
  static const String endpointKey = 'routing_endpoint';
  static const String apiKeyKey = 'routing_api_key';
  static const String priorityKey = 'routing_priority';
  static const String avoidKey = 'routing_avoid';

  /// A public Valhalla deployment, offered in Settings as a labelled
  /// suggestion and **never** used as a default.
  ///
  /// Public demo servers are a courtesy: they rate limit, they change, and
  /// they can disappear without notice. Wiring one in as the out-of-the-box
  /// behaviour would make every user of this app a load problem for someone
  /// else's project, and would make routing look broken the day it stops.
  /// The Settings screen shows this with that warning attached.
  static const String publicDemoEndpoint = 'https://valhalla1.openstreetmap.de';

  RoutingProviderKind _kind = RoutingProviderKind.none;
  String _endpoint = '';
  String _apiKey = '';
  RoutePreferences _preferences = const RoutePreferences();
  bool _loaded = false;

  RoutingProviderKind get kind => _kind;
  String get endpoint => _endpoint;
  RoutePreferences get preferences => _preferences;
  bool get isLoaded => _loaded;

  /// Whether a key has been stored, without handing it out.
  bool get hasApiKey => _apiKey.isNotEmpty;

  /// The key itself, for the provider factory only.
  ///
  /// Nothing in the UI reads this — [hasApiKey] is what Settings shows — and
  /// every caller that takes it is one more place a key could be printed.
  String get apiKey => _apiKey;

  /// Whether routing could work right now.
  bool get isConfigured =>
      _kind != RoutingProviderKind.none &&
      (!_kind.requiresEndpoint || _endpoint.trim().isNotEmpty);

  /// Why it cannot, in one line.
  String? get problem {
    if (_kind == RoutingProviderKind.none) {
      return 'No routing service is set up. Choose one to plan routes.';
    }
    if (_kind.requiresEndpoint && _endpoint.trim().isEmpty) {
      return '${_kind.label} needs a server address before it can plan routes.';
    }
    return null;
  }

  Future<void> load() async {
    _kind = RoutingProviderKind.fromName(await _store.read(providerKey));
    _endpoint = await _store.read(endpointKey) ?? '';
    _apiKey = await _store.read(apiKeyKey) ?? '';

    _preferences = RoutePreferences(
      priority: RoutePriority.fromName(await _store.read(priorityKey)),
      avoid: _decodeAvoid(await _store.read(avoidKey)),
    );

    _loaded = true;
    notifyListeners();
  }

  Future<void> setKind(RoutingProviderKind kind) async {
    if (_kind == kind) return;
    _kind = kind;
    notifyListeners();
    await _store.write(providerKey, kind.name);
  }

  Future<void> setEndpoint(String endpoint) async {
    final trimmed = endpoint.trim();
    if (_endpoint == trimmed) return;
    _endpoint = trimmed;
    notifyListeners();
    await _store.write(endpointKey, trimmed);
  }

  Future<void> setApiKey(String key) async {
    _apiKey = key.trim();
    notifyListeners();
    await _store.write(apiKeyKey, _apiKey);
  }

  Future<void> setPriority(RoutePriority priority) async {
    if (_preferences.priority == priority) return;
    _preferences = _preferences.copyWith(priority: priority);
    notifyListeners();
    await _store.write(priorityKey, priority.name);
  }

  Future<void> setAvoidance(RoadAvoidance avoidance, bool avoid) async {
    final next = {..._preferences.avoid};
    if (avoid) {
      next.add(avoidance);
    } else {
      next.remove(avoidance);
    }

    if (next.length == _preferences.avoid.length &&
        next.containsAll(_preferences.avoid)) {
      return;
    }

    _preferences = _preferences.copyWith(avoid: next);
    notifyListeners();
    await _store.write(avoidKey, next.map((a) => a.name).join(','));
  }

  /// Drops preferences the active backend cannot honour.
  RoutePreferences preferencesFor(RoutingCapabilities capabilities) =>
      capabilities.clamp(_preferences);

  @visibleForTesting
  void resetCache() {
    _kind = RoutingProviderKind.none;
    _endpoint = '';
    _apiKey = '';
    _preferences = const RoutePreferences();
    _loaded = false;
  }

  static Set<RoadAvoidance> _decodeAvoid(String? stored) {
    if (stored == null || stored.isEmpty) return const {};

    return {
      for (final name in stored.split(','))
        if (RoadAvoidance.fromName(name.trim()) case final a?) a,
    };
  }
}
