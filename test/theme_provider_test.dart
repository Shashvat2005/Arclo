import 'package:car_tracker/providers/theme_provider.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'theme is restored before the UI mounts and uses the latest selection',
    () async {
      final store = InMemorySettingsStore();
      final first = await ThemeProvider.load(store);
      addTearDown(first.dispose);
      expect(first.themeMode, ThemeMode.light);
      final dark = first.setThemeMode(ThemeMode.dark);
      final system = first.setThemeMode(ThemeMode.system);
      await Future.wait([dark, system]);
      final reloaded = await ThemeProvider.load(store);
      addTearDown(reloaded.dispose);
      expect(reloaded.themeMode, ThemeMode.system);
    },
  );
}
