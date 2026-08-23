import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// Every `.dart` file under `lib/`.
List<File> libFiles() => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .where((file) => file.path.endsWith('.dart'))
    .toList();

/// A file's code, with comments and string-free prose stripped.
///
/// The same trick the isolation tests use: several of these files explain in
/// prose exactly the thing being searched for, and a naive substring match
/// would fail on the comment that documents the rule.
String codeOf(File file) => file
    .readAsStringSync()
    .replaceAll(RegExp(r'^\s*///.*$', multiLine: true), '')
    .replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '')
    .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');

/// Everything `main.dart` can reach, following imports transitively.
///
/// What ships is not what is on disk: Dart tree-shakes anything no reachable
/// library imports. This is how a design study with hard-coded numbers can
/// sit in the repository without being part of the app.
Set<String> reachableFromMain() {
  final seen = <String>{};
  final queue = <String>['lib/main.dart'];

  while (queue.isNotEmpty) {
    final path = queue.removeLast();
    if (!seen.add(path)) continue;

    final file = File(path);
    if (!file.existsSync()) continue;

    for (final match in RegExp(
      r"""import\s+'package:car_tracker/([^']+)'""",
    ).allMatches(file.readAsStringSync())) {
      queue.add('lib/${match.group(1)}');
    }
  }

  return seen;
}

/// PNG colour type 2: three channels, no alpha.
const int _rgb = 2;

/// PNG colour type 6: three channels plus alpha.
const int _rgba = 6;

/// Width, height and colour type, read straight from a PNG's IHDR chunk.
///
/// Cheaper and more precise than decoding the image, and the only three facts
/// the App Store cares about before it will accept an icon.
({int width, int height, int colourType}) _pngHeader(File file) {
  final bytes = file.readAsBytesSync();
  expect(bytes.length, greaterThan(33), reason: '${file.path} is truncated');
  expect(bytes.sublist(0, 8), const [
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
  ], reason: '${file.path} is not a PNG');

  final data = ByteData.sublistView(bytes);
  return (
    width: data.getUint32(16),
    height: data.getUint32(20),
    colourType: data.getUint8(25),
  );
}

/// FNV-1a, 64-bit. Enough to say "this is byte-for-byte that file", and it
/// needs no dependency to say it.
int _fnv1a64(List<int> bytes) {
  var hash = 0xcbf29ce484222325;
  for (final byte in bytes) {
    hash ^= byte;
    hash *= 0x100000001b3;
  }
  return hash;
}

void main() {
  group('nothing unfinished is reachable', () {
    test('the design studies are not part of the app', () {
      final reachable = reachableFromMain();

      // Both are documented studies: hard-coded readouts, an illustrated map,
      // and buttons that do nothing. Retained deliberately, and harmless only
      // for as long as nothing routes to them — which is what this asserts,
      // rather than trusting the comment that says so.
      for (final path in const [
        'lib/screens/tracking/live_tracking_screen.dart',
        'lib/screens/onboarding/name_screen.dart',
      ]) {
        expect(File(path).existsSync(), isTrue, reason: '$path vanished');
        expect(
          reachable,
          isNot(contains(path)),
          reason: '$path is now reachable from main, and it shows fake data',
        );
      }
    });

    test('no reachable screen has a button that does nothing', () {
      final offenders = <String>[];

      for (final path in reachableFromMain()) {
        final file = File(path);
        if (!file.existsSync()) continue;

        final code = codeOf(file);
        if (RegExp(r'on(Tap|Pressed):\s*\(\)\s*\{\s*\}').hasMatch(code)) {
          offenders.add(path);
        }
      }

      // Settings shipped two of these — Privacy Policy and Terms of Service —
      // as rows that looked tappable and were not.
      expect(offenders, isEmpty);
    });

    test('no leftover scratch screen is in the tree', () {
      for (final file in libFiles()) {
        expect(
          RegExp(
            r'/(test|demo|scratch|sandbox|playground)\.dart$',
          ).hasMatch(file.path),
          isFalse,
          reason: '${file.path} looks like a development screen',
        );
      }
    });
  });

  group('no secrets in the source', () {
    test('the MapTiler key is supplied at build time, never written down', () {
      final provider = File(
        'lib/core/map/map_provider.dart',
      ).readAsStringSync();

      // The only place a build-time key enters the app.
      expect(provider, contains("String.fromEnvironment"));
      expect(provider, contains("'MAPTILER_API_KEY'"));

      for (final file in libFiles()) {
        final code = codeOf(file);

        // MapTiler keys are 32 alphanumerics; Mapbox tokens start `pk.`/`sk.`.
        expect(
          RegExp(r"'[A-Za-z0-9]{32}'").hasMatch(code),
          isFalse,
          reason: '${file.path} contains something shaped like an API key',
        );
        expect(
          RegExp(r"'(pk|sk)\.[A-Za-z0-9._-]{20,}'").hasMatch(code),
          isFalse,
          reason: '${file.path} contains something shaped like a token',
        );
      }
    });

    test('nothing logs a key', () {
      for (final file in libFiles()) {
        final code = codeOf(file);

        for (final match in RegExp(
          r'debugPrint\((.*?)\);',
          dotAll: true,
        ).allMatches(code)) {
          final logged = match.group(1)!;

          // The providers hold keys in fields and locals with these names; a
          // failure message that interpolated one would put it in the console
          // and in any crash report that scrapes it.
          for (final secret in const [
            'apiKey',
            '_apiKey',
            'maptilerKey',
            '_maptilerKey',
            'mapTilerKeyForServices',
            'tileUrl',
          ]) {
            expect(
              logged.contains(secret),
              isFalse,
              reason: '${file.path} logs $secret',
            );
          }
        }
      }
    });
  });

  group('the release metadata says what this app is', () {
    test('the pubspec description is not the template one', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();

      expect(pubspec, isNot(contains('A new Flutter project')));
      expect(pubspec, contains('version: 1.0.0'));
    });

    test('iOS declares why it wants location, including in the background', () {
      final plist = File('ios/Runner/Info.plist').readAsStringSync();

      // Missing or empty usage strings are an App Store rejection, and a
      // background mode without the always-usage string is a permission
      // prompt the user can never say yes to.
      for (final key in const [
        'NSLocationWhenInUseUsageDescription',
        'NSLocationAlwaysAndWhenInUseUsageDescription',
      ]) {
        expect(plist, contains(key));
        final value = RegExp(
          '<key>$key</key>\\s*<string>([^<]*)</string>',
        ).firstMatch(plist)?.group(1);
        expect(value, isNotNull, reason: '$key has no string');
        expect(value!.trim().length, greaterThan(20), reason: '$key is a stub');
      }

      expect(plist, contains('<key>UIBackgroundModes</key>'));
      expect(plist, contains('<string>location</string>'));
      expect(plist, contains('<string>Car Tracker</string>'));
    });

    test('the app icon set is complete and well formed', () {
      final contents = File(
        'ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json',
      );
      expect(contents.existsSync(), isTrue);

      final images =
          (jsonDecode(contents.readAsStringSync())
                  as Map<String, Object?>)['images']
              as List;

      for (final entry in images.cast<Map<String, Object?>>()) {
        final name = entry['filename'] as String?;
        expect(name, isNotNull, reason: 'an icon slot declares no file');

        final file = File(
          'ios/Runner/Assets.xcassets/AppIcon.appiconset/$name',
        );
        expect(file.existsSync(), isTrue, reason: '$name is missing');
        expect(file.lengthSync(), greaterThan(0), reason: '$name is empty');
        expect(entry['size'], '1024x1024', reason: '$name is not 1024pt');
      }
    });

    test('all three iOS appearances are declared', () {
      final images =
          (jsonDecode(
                    File(
                      'ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json',
                    ).readAsStringSync(),
                  )
                  as Map<String, Object?>)['images']
              as List;

      String appearanceOf(Map<String, Object?> entry) {
        final appearances = entry['appearances'] as List?;
        if (appearances == null || appearances.isEmpty) return 'any';
        return (appearances.first as Map)['value'] as String;
      }

      // Xcode generates every smaller size from these three, so the set is
      // complete at 1024 or not at all. A missing dark entry is invisible
      // until someone switches appearance on a real device.
      expect(images.cast<Map<String, Object?>>().map(appearanceOf).toSet(), {
        'any',
        'dark',
        'tinted',
      });
    });

    test('the App Store icon carries no alpha channel', () {
      // App Store validation rejects a primary icon with transparency, and it
      // rejects it at upload — after the build, after the archive. The PNG
      // header says so in 26 bytes, so there is no reason to find out later.
      for (final (name, expected) in const [
        ('AppIcon-1024-light.png', _rgb),
        ('AppIcon-1024-dark.png', _rgb),
        // The tinted variant is the exception: iOS wants a grayscale mark on
        // transparency and applies the user's tint to it.
        ('AppIcon-1024-tinted.png', _rgba),
      ]) {
        final header = _pngHeader(
          File('ios/Runner/Assets.xcassets/AppIcon.appiconset/$name'),
        );

        expect(header.width, 1024, reason: '$name is not 1024 wide');
        expect(header.height, 1024, reason: '$name is not 1024 tall');
        expect(
          header.colourType,
          expected,
          reason: expected == _rgb
              ? '$name has an alpha channel and will fail App Store validation'
              : '$name lost its alpha channel',
        );
      }
    });

    test('no icon is the Flutter placeholder any more', () {
      // Every slot — iOS and all five Android densities — held this exact
      // file. An app that ships it goes on the home screen as a Flutter demo.
      const flutterTemplate = 3595753017437943552;

      final icons = [
        ...Directory(
          'ios/Runner/Assets.xcassets/AppIcon.appiconset',
        ).listSync(),
        ...Directory('android/app/src/main/res').listSync(recursive: true),
      ].whereType<File>().where((f) => f.path.endsWith('.png'));

      expect(icons, isNotEmpty);

      for (final file in icons) {
        expect(
          _fnv1a64(file.readAsBytesSync()),
          isNot(flutterTemplate),
          reason: '${file.path} is still the Flutter template icon',
        );
      }
    });

    test('the Android launcher icon is adaptive, themed and named', () {
      final adaptive = File(
        'android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml',
      );
      expect(adaptive.existsSync(), isTrue);

      final xml = adaptive.readAsStringSync();
      expect(xml, contains('<background'));
      expect(xml, contains('<foreground'));
      // Android 13+ themed icons. Without it the launcher falls back to a
      // shrunken full-colour icon on a themed background, which looks broken.
      expect(xml, contains('<monochrome'));

      // Every density the adaptive icon references, light and night.
      for (final bucket in const [
        'mdpi',
        'hdpi',
        'xhdpi',
        'xxhdpi',
        'xxxhdpi',
      ]) {
        for (final path in [
          'mipmap-$bucket/ic_launcher_foreground.png',
          'mipmap-$bucket/ic_launcher_monochrome.png',
          'mipmap-$bucket/ic_launcher.png',
          'mipmap-night-$bucket/ic_launcher_foreground.png',
        ]) {
          expect(
            File('android/app/src/main/res/$path').existsSync(),
            isTrue,
            reason: '$path is missing',
          );
        }
      }

      for (final dir in const ['values', 'values-night']) {
        expect(
          File(
            'android/app/src/main/res/$dir/ic_launcher_background.xml',
          ).readAsStringSync(),
          contains('ic_launcher_background'),
        );
      }

      // The label under the icon. It shipped as the package name.
      expect(
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
        contains('android:label="Car Tracker"'),
      );
    });
  });
}
