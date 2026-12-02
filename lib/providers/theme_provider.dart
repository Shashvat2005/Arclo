import 'package:car_tracker/services/settings_store.dart';
import 'package:flutter/material.dart';

class ThemeProvider extends ChangeNotifier {
  ThemeProvider({ThemeMode initialMode = ThemeMode.light, SettingsStore? store})
    : _themeMode = initialMode,
      _store = store;

  static const _key = 'themeMode';
  final SettingsStore? _store;
  ThemeMode _themeMode;
  Future<void> _pendingSave = Future.value();

  static Future<ThemeProvider> load([
    SettingsStore store = const DatabaseSettingsStore(),
  ]) async {
    final saved = await store.read(_key);
    final mode = ThemeMode.values
        .where((mode) => mode.name == saved)
        .firstOrNull;
    return ThemeProvider(initialMode: mode ?? ThemeMode.light, store: store);
  }

  ThemeMode get themeMode => _themeMode;

  bool get isDarkMode {
    switch (_themeMode) {
      case ThemeMode.dark:
        return true;
      case ThemeMode.light:
        return false;
      case ThemeMode.system:
        return WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark;
    }
  }

  Future<void> setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) return _pendingSave;
    _themeMode = mode;
    final store = _store;
    if (store != null) {
      final write = _pendingSave.then((_) => store.write(_key, mode.name));
      _pendingSave = write.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {},
      );
    }
    notifyListeners();
    return _pendingSave;
  }

  Future<void> toggleTheme() => setThemeMode(switch (_themeMode) {
    ThemeMode.dark => ThemeMode.light,
    ThemeMode.light => ThemeMode.system,
    ThemeMode.system => ThemeMode.dark,
  });
}
