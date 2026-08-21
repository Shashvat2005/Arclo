import 'package:car_tracker/core/map/map_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('tile URL validation', () {
    test('a well-formed XYZ template is accepted', () {
      expect(
        MapProviders.isValidTileUrl(
          'https://tiles.example.com/{z}/{x}/{y}.png',
        ),
        isTrue,
      );
      expect(
        MapProviders.isValidTileUrl('http://192.168.1.9:8080/{z}/{x}/{y}'),
        isTrue,
      );
    });

    test('a template missing a placeholder is not', () {
      // Every one of these would request the same tile forever.
      expect(
        MapProviders.isValidTileUrl('https://tiles.example.com/{x}/{y}.png'),
        isFalse,
      );
      expect(
        MapProviders.isValidTileUrl('https://tiles.example.com/{z}/{y}.png'),
        isFalse,
      );
      expect(
        MapProviders.isValidTileUrl('https://tiles.example.com/{z}/{x}.png'),
        isFalse,
      );
    });

    test('a non-http scheme is not', () {
      expect(
        MapProviders.isValidTileUrl('ftp://tiles.example.com/{z}/{x}/{y}'),
        isFalse,
      );
      expect(
        MapProviders.isValidTileUrl('file:///tiles/{z}/{x}/{y}.png'),
        isFalse,
      );
    });

    test('nonsense is not', () {
      for (final url in [
        '',
        '   ',
        'not a url {z}/{x}/{y}',
        'tiles.example.com/{z}/{x}/{y}',
      ]) {
        expect(MapProviders.isValidTileUrl(url), isFalse, reason: '"$url"');
      }
    });

    test('the problem is named, so the form can explain itself', () {
      expect(
        MapProviders.tileUrlProblem(''),
        MapProviderProblem.missingTileUrl,
      );
      expect(
        MapProviders.tileUrlProblem('https://example.com/tiles.png'),
        MapProviderProblem.invalidTileUrl,
      );
      expect(
        MapProviders.tileUrlProblem('https://example.com/{z}/{x}/{y}.png'),
        isNull,
      );
    });
  });

  group('MapTiler', () {
    test('a key produces a usable configuration', () {
      final config = MapProviders.resolve(
        kind: MapProviderKind.maptiler,
        maptilerKey: 'test-key',
      );

      expect(config.isUsable, isTrue);
      expect(config.kind, MapProviderKind.maptiler);
      expect(config.tileUrl, contains('{z}/{x}/{y}'));
      expect(config.tileUrl, contains('key=test-key'));
      expect(config.attribution, isNotEmpty);
    });

    test('no key is a named problem, not a broken URL', () {
      // The compiled-in key is empty in a test build, so this is the state a
      // developer without --dart-define actually sees.
      final config = MapProviders.resolve(kind: MapProviderKind.maptiler);

      expect(config.isUsable, isFalse);
      expect(config.problem, MapProviderProblem.missingApiKey);
      expect(config.tileUrl, isEmpty);
      // Says what to do about it: the working alternative needs no key.
      expect(config.problem!.message, contains('OpenStreetMap'));
    });

    test('a blank key counts as no key', () {
      final config = MapProviders.resolve(
        kind: MapProviderKind.maptiler,
        maptilerKey: '   ',
      );

      expect(config.problem, MapProviderProblem.missingApiKey);
    });

    test('the style changes the tiles, and is named for the user', () {
      final standard = MapProviders.resolve(
        kind: MapProviderKind.maptiler,
        style: MapStyle.standard,
        maptilerKey: 'k',
      );
      final dark = MapProviders.resolve(
        kind: MapProviderKind.maptiler,
        style: MapStyle.dark,
        maptilerKey: 'k',
      );

      expect(standard.tileUrl, isNot(dark.tileUrl));
      expect(dark.name, contains('Dark'));
    });

    test('the key never appears in debug output', () {
      final config = MapProviders.resolve(
        kind: MapProviderKind.maptiler,
        maptilerKey: 'super-secret-key',
      );

      // toString is exactly what ends up in a log line or an error report.
      expect(config.toString(), isNot(contains('super-secret-key')));
      expect(config.toString(), contains('maptiler'));
    });
  });

  group('custom providers', () {
    test('a plain server needs no key at all', () {
      final config = MapProviders.resolve(
        kind: MapProviderKind.custom,
        custom: const CustomProviderSettings(
          tileUrl: 'https://tiles.example.com/{z}/{x}/{y}.png',
          name: 'My tiles',
          attribution: '© Example',
        ),
      );

      expect(config.isUsable, isTrue);
      expect(config.tileUrl, 'https://tiles.example.com/{z}/{x}/{y}.png');
      expect(config.name, 'My tiles');
      expect(config.attribution, '© Example');
    });

    test('a key is appended as a query parameter when there is one', () {
      final config = MapProviders.resolve(
        kind: MapProviderKind.custom,
        custom: const CustomProviderSettings(
          tileUrl: 'https://tiles.example.com/{z}/{x}/{y}.png',
          apiKey: 'abc',
        ),
      );

      expect(config.tileUrl, endsWith('?key=abc'));
    });

    test('an existing query string is extended, not replaced', () {
      final config = MapProviders.resolve(
        kind: MapProviderKind.custom,
        custom: const CustomProviderSettings(
          tileUrl: 'https://tiles.example.com/{z}/{x}/{y}.png?style=night',
          apiKey: 'abc',
        ),
      );

      expect(config.tileUrl, contains('style=night'));
      expect(config.tileUrl, contains('&key=abc'));
    });

    test('a {key} placeholder is honoured where the server wants it', () {
      final config = MapProviders.resolve(
        kind: MapProviderKind.custom,
        custom: const CustomProviderSettings(
          tileUrl: 'https://tiles.example.com/{key}/{z}/{x}/{y}.png',
          apiKey: 'abc',
        ),
      );

      expect(config.tileUrl, 'https://tiles.example.com/abc/{z}/{x}/{y}.png');
      expect(config.tileUrl, isNot(contains('?key=')));
    });

    test('an unconfigured custom provider says so', () {
      final config = MapProviders.resolve(kind: MapProviderKind.custom);

      expect(config.isUsable, isFalse);
      expect(config.problem, MapProviderProblem.missingTileUrl);
    });

    test('a malformed URL is refused rather than handed to the map', () {
      final config = MapProviders.resolve(
        kind: MapProviderKind.custom,
        custom: const CustomProviderSettings(tileUrl: 'https://example.com'),
      );

      expect(config.isUsable, isFalse);
      expect(config.problem, MapProviderProblem.invalidTileUrl);
      expect(config.tileUrl, isEmpty);
    });

    test('an unnamed provider still has something to call it', () {
      final config = MapProviders.resolve(
        kind: MapProviderKind.custom,
        custom: const CustomProviderSettings(
          tileUrl: 'https://tiles.example.com/{z}/{x}/{y}.png',
        ),
      );

      expect(config.name, isNotEmpty);
    });

    test('custom settings keep their key out of debug output', () {
      const settings = CustomProviderSettings(
        tileUrl: 'https://tiles.example.com/{z}/{x}/{y}.png',
        apiKey: 'super-secret-key',
      );

      expect(settings.toString(), isNot(contains('super-secret-key')));
      expect(settings.toString(), contains('set'));
    });
  });

  group('stored names round-trip', () {
    test('a provider kind survives being written and read back', () {
      for (final kind in MapProviderKind.values) {
        expect(MapProviderKind.fromName(kind.name), kind);
      }
    });

    test('a style survives being written and read back', () {
      for (final style in MapStyle.values) {
        expect(MapStyle.fromName(style.name), style);
      }
    });

    test('an unknown stored value falls back to the default', () {
      // Nothing stored is what a fresh install looks like, and it has to land
      // on the provider that needs no account.
      expect(MapProviderKind.fromName(null), MapProviderKind.openStreetMap);
      expect(
        MapProviderKind.fromName('nonsense'),
        MapProviderKind.openStreetMap,
      );
      expect(MapStyle.fromName('nonsense'), MapStyle.standard);
    });

    test('a provider stored by an earlier version is still honoured', () {
      // The names these were written under must not drift, or an existing
      // user's choice silently becomes the new default.
      expect(MapProviderKind.fromName('maptiler'), MapProviderKind.maptiler);
      expect(MapProviderKind.fromName('custom'), MapProviderKind.custom);
      expect(MapStyle.fromName('standard'), MapStyle.standard);
      expect(MapStyle.fromName('dark'), MapStyle.dark);
    });
  });

  group('OpenStreetMap', () {
    test('draws with no key and no configuration at all', () {
      final config = MapProviders.resolve(kind: MapProviderKind.openStreetMap);

      expect(config.isUsable, isTrue);
      expect(config.problem, isNull);
      expect(config.tileUrl, contains('{z}/{x}/{y}'));
      expect(config.tileUrl, isNot(contains('key')));
    });

    test('credits OpenStreetMap, because the licence requires it', () {
      final config = MapProviders.resolve(kind: MapProviderKind.openStreetMap);

      expect(config.attribution, contains('OpenStreetMap'));
    });

    test('a MapTiler key lying around changes nothing', () {
      // The two are independent: having a key must not quietly switch what is
      // drawn out from under a user who chose OpenStreetMap.
      final withKey = MapProviders.resolve(
        kind: MapProviderKind.openStreetMap,
        maptilerKey: 'k',
      );

      expect(withKey.tileUrl, MapProviders.osmTemplate);
    });
  });

  group('the styles a provider actually has', () {
    test('OpenStreetMap and custom servers serve exactly one look', () {
      for (final kind in [
        MapProviderKind.openStreetMap,
        MapProviderKind.custom,
      ]) {
        expect(kind.supportedStyles, [MapStyle.standard], reason: kind.name);
        expect(
          MapProviders.resolve(kind: kind).hasStyleChoice,
          isFalse,
          reason: '${kind.name} has nothing to choose between',
        );
      }
    });

    test('MapTiler offers more than the two it used to', () {
      final styles = MapProviderKind.maptiler.supportedStyles;

      expect(styles.length, greaterThan(2));
      expect(styles, contains(MapStyle.standard));
      expect(styles, contains(MapStyle.dark));
      expect(styles, contains(MapStyle.satellite));
      expect(
        MapProviders.resolve(
          kind: MapProviderKind.maptiler,
          maptilerKey: 'k',
        ).hasStyleChoice,
        isTrue,
      );
    });

    test('a style a provider cannot draw is never offered', () {
      // Satellite is a MapTiler product. Neither of the others may claim it.
      expect(
        MapProviderKind.openStreetMap.supports(MapStyle.satellite),
        isFalse,
      );
      expect(MapProviderKind.custom.supports(MapStyle.satellite), isFalse);
      expect(MapProviderKind.maptiler.supports(MapStyle.satellite), isTrue);
    });

    test('every style is presentable, and none is a duplicate', () {
      final ids = <String>{};

      for (final style in MapStyle.values) {
        expect(style.label, isNotEmpty, reason: style.name);
        expect(style.description, isNotEmpty, reason: style.name);
        expect(
          ids.add(style.maptilerId),
          isTrue,
          reason: '${style.name} repeats a MapTiler id',
        );
      }
    });

    test('each style asks MapTiler for its own map', () {
      final urls = <String>{};

      for (final style in MapProviderKind.maptiler.supportedStyles) {
        final config = MapProviders.resolve(
          kind: MapProviderKind.maptiler,
          style: style,
          maptilerKey: 'k',
        );

        expect(config.isUsable, isTrue, reason: style.name);
        expect(config.style, style);
        expect(config.tileUrl, contains(style.maptilerId));
        expect(config.name, contains(style.label));
        expect(
          urls.add(config.tileUrl),
          isTrue,
          reason: '${style.name} requests the same tiles as another style',
        );
      }
    });

    test('imagery is requested as JPEG and everything else as PNG', () {
      // Asking the raster endpoint for a PNG of an aerial photograph is a
      // much larger download for no visible gain.
      expect(MapStyle.satellite.format, MapTileFormat.jpg);
      expect(MapStyle.hybrid.format, MapTileFormat.jpg);
      expect(MapStyle.standard.format, MapTileFormat.png);

      expect(
        MapProviders.maptilerTemplate(MapStyle.satellite),
        endsWith('.jpg'),
      );
      expect(
        MapProviders.maptilerTemplate(MapStyle.standard),
        endsWith('.png'),
      );
    });

    test('a style chosen for MapTiler is ignored, not lost, elsewhere', () {
      expect(
        MapProviders.effectiveStyle(
          MapProviderKind.openStreetMap,
          MapStyle.satellite,
        ),
        MapStyle.standard,
      );
      expect(
        MapProviders.effectiveStyle(
          MapProviderKind.maptiler,
          MapStyle.satellite,
        ),
        MapStyle.satellite,
      );
    });

    test('an unsupported style cannot produce a broken URL', () {
      final config = MapProviders.resolve(
        kind: MapProviderKind.openStreetMap,
        style: MapStyle.satellite,
      );

      expect(config.isUsable, isTrue);
      expect(config.tileUrl, MapProviders.osmTemplate);
      expect(config.style, MapStyle.standard);
    });
  });
}
