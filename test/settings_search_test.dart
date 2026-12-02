import 'package:car_tracker/screens/settings/search/settings_search_entry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('settings search ranks exact names, synonyms, and mistyped words', () {
    final cases = {
      'app storage': SettingsSearchEntry.storage,
      'where can I find the disk space': SettingsSearchEntry.storage,
      'how do I change my car arrow': SettingsSearchEntry.markerColor,
      'GPS battery': SettingsSearchEntry.accuracy,
      'restore trips': SettingsSearchEntry.importFolder,
      'minimun heading speed': SettingsSearchEntry.courseSpeed,
      'vehcile marker color': SettingsSearchEntry.markerColor,
      'satellit': SettingsSearchEntry.mapStyle,
      'how do I make my map dark': SettingsSearchEntry.mapStyle,
    };
    for (final entry in cases.entries) {
      final results = SettingsSearchEntry.search(
        entry.key,
        SettingsSearchEntry.values,
      );
      expect(results, isNotEmpty, reason: entry.key);
      expect(results.first, entry.value, reason: entry.key);
    }
  });

  test(
    'settings search ignores unavailable destinations and unrelated words',
    () {
      expect(
        SettingsSearchEntry.search('maptiler token', [
          SettingsSearchEntry.provider,
        ]),
        isEmpty,
      );
      expect(
        SettingsSearchEntry.search(
          'xyzzy marmalade',
          SettingsSearchEntry.values,
        ),
        isEmpty,
      );
    },
  );
}
