import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:flutter/foundation.dart';

/// The travel mode in force, and the one the app starts in.
///
/// Two values, one of them stored, because they answer different questions:
///
///  * [defaultMode] is the user's usual way of getting around. It is a
///    preference, it lives in Settings, and it is persisted.
///  * [current] is how they are travelling *right now*. It lives on Home, it
///    changes as often as the day does, and it is not persisted — a new
///    session starts from the default again.
///
/// Storing both would mean asking the user to configure the same thing twice
/// and then keeping the two in sync forever. Storing only [current] would mean
/// a single walk quietly redefines what the app assumes next month.
class TravelModeService extends ChangeNotifier {
  TravelModeService._(this._store);

  static final TravelModeService instance = TravelModeService._(
    const DatabaseSettingsStore(),
  );

  /// An isolated instance for tests, so they neither share state with the
  /// running app nor wait on SQLite.
  @visibleForTesting
  factory TravelModeService.withStore(SettingsStore store) =>
      TravelModeService._(store);

  final SettingsStore _store;

  static const String defaultModeKey = 'travel_mode_default';

  TravelMode _default = TravelMode.defaultMode;
  TravelMode? _current;
  bool _loaded = false;

  /// The mode a new session starts in. Persisted.
  TravelMode get defaultMode => _default;

  /// The mode in force. Falls back to the default until Home changes it.
  TravelMode get current => _current ?? _default;

  bool get isLoaded => _loaded;

  /// Whether the current mode has been changed away from the default for this
  /// session, which is what Settings uses to explain the two to each other.
  bool get isOverridden => _current != null && _current != _default;

  Future<void> load() async {
    // Nothing stored is an existing user who never chose, and every trip they
    // have recorded was a drive. Car is not a guess for them, it is what the
    // app was.
    _default = TravelMode.fromName(await _store.read(defaultModeKey));
    _loaded = true;
    notifyListeners();
  }

  /// Changes what the app assumes from now on. Persisted.
  ///
  /// Also moves the current mode, unless the user has deliberately set a
  /// different one for this session — changing the default from Settings
  /// should not silently undo a choice made on Home.
  Future<void> setDefaultMode(TravelMode mode) async {
    if (_default == mode) return;

    final wasFollowingDefault = !isOverridden;
    _default = mode;
    if (wasFollowingDefault) _current = null;

    notifyListeners();
    await _store.write(defaultModeKey, mode.name);
  }

  /// Changes the mode for this session only.
  void setCurrent(TravelMode mode) {
    if (current == mode) return;
    _current = mode;
    notifyListeners();
  }

  /// Back to the default, e.g. at the end of a session.
  void clearCurrent() {
    if (_current == null) return;
    _current = null;
    notifyListeners();
  }

  @visibleForTesting
  void resetCache() {
    _default = TravelMode.defaultMode;
    _current = null;
    _loaded = false;
  }
}
