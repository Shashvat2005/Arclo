import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';

/// Lets a widget test mount a map that can actually draw.
///
/// flutter_map caches tiles on disk, which means building a `TileLayer` asks
/// path_provider for the app cache directory — a plugin call with no platform
/// behind it in a widget test, so it throws. Until the app defaulted to
/// OpenStreetMap this never came up: the default provider had no key, so no
/// tile layer was ever built and the question never arose.
///
/// Points the plugin at a scratch directory belonging to this test file alone,
/// for the same reason the database is isolated per file — `flutter test` runs
/// files concurrently.
///
/// [name] should be unique per test file.
void stubTileCache(String name) {
  // Idempotent, and needed here because several map tests reach this before
  // their first testWidgets would have brought the binding up.
  TestWidgetsFlutterBinding.ensureInitialized();

  final directory = Directory(
    join(Directory.current.path, '.dart_tool', 'test_tile_cache', name),
  )..createSync(recursive: true);

  const channel = MethodChannel('plugins.flutter.io/path_provider');

  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async => directory.path);
}
