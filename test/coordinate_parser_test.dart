import 'package:car_tracker/core/navigation/coordinate_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  group('coordinates the user typed', () {
    test('a comma-separated pair', () {
      final point = CoordinateParser.parse('28.6139, 77.2090')!;

      expect(point.latitude, closeTo(28.6139, 0.00001));
      expect(point.longitude, closeTo(77.2090, 0.00001));
    });

    test('a space-separated pair', () {
      final point = CoordinateParser.parse('28.6139 77.2090')!;

      expect(point.latitude, closeTo(28.6139, 0.00001));
      expect(point.longitude, closeTo(77.2090, 0.00001));
    });

    test('negative values, south and west of zero', () {
      final point = CoordinateParser.parse('-6.1754, 106.8272')!;

      expect(point.latitude, closeTo(-6.1754, 0.00001));
      expect(point.longitude, closeTo(106.8272, 0.00001));
    });

    test('surrounding whitespace and degree signs are tolerated', () {
      expect(CoordinateParser.parse('  28.6139°,77.2090°  '), isNotNull);
      expect(CoordinateParser.parse('51.5, -0.12'), isNotNull);
    });

    test('zero is a real coordinate', () {
      final point = CoordinateParser.parse('0, 0')!;

      expect(point.latitude, 0);
      expect(point.longitude, 0);
    });

    test('whole degrees without a decimal point', () {
      final point = CoordinateParser.parse('28, 77')!;

      expect(point.latitude, 28);
      expect(point.longitude, 77);
    });
  });

  group('what is not a coordinate', () {
    test('a latitude beyond the poles', () {
      // The example from the spec. Read latitude-first it is out of range,
      // and reinterpreting it as a longitude would send the user to a
      // different hemisphere without saying so.
      expect(CoordinateParser.parse('100, 20'), isNull);
    });

    test('a longitude beyond the meridian', () {
      expect(CoordinateParser.parse('28.1, 200'), isNull);
      expect(CoordinateParser.parse('28.1, -200'), isNull);
    });

    test('words', () {
      expect(CoordinateParser.parse('abc, xyz'), isNull);
      expect(CoordinateParser.parse('India Gate'), isNull);
      expect(CoordinateParser.parse('Connaught Place'), isNull);
    });

    test('a single number', () {
      expect(CoordinateParser.parse('28.1'), isNull);
      expect(CoordinateParser.parse('28'), isNull);
    });

    test('three numbers', () {
      expect(CoordinateParser.parse('28.1, 77.2, 12'), isNull);
    });

    test('an empty string', () {
      expect(CoordinateParser.parse(''), isNull);
      expect(CoordinateParser.parse('   '), isNull);
    });

    test('a house number that happens to contain digits', () {
      expect(CoordinateParser.parse('221B Baker Street'), isNull);
      expect(CoordinateParser.parse('Sector 17'), isNull);
    });
  });

  group('longitude first, when it says so', () {
    test('hemisphere letters allow either order unambiguously', () {
      final lonFirst = CoordinateParser.parse('106.8272 E, 6.1754 S')!;

      expect(lonFirst.latitude, closeTo(-6.1754, 0.00001));
      expect(lonFirst.longitude, closeTo(106.8272, 0.00001));
    });

    test('and the ordinary order still works with letters', () {
      final latFirst = CoordinateParser.parse('28.6139 N, 77.2090 E')!;

      expect(latFirst.latitude, closeTo(28.6139, 0.00001));
      expect(latFirst.longitude, closeTo(77.2090, 0.00001));
    });

    test('letters may lead the number', () {
      final point = CoordinateParser.parse('N 51.5074, W 0.1278')!;

      expect(point.latitude, closeTo(51.5074, 0.00001));
      expect(point.longitude, closeTo(-0.1278, 0.00001));
    });

    test('a bare pair is never silently swapped', () {
      // 100 is not a latitude. Guessing that the user meant longitude-first
      // would resolve it to a point 80° away from the one they typed, with
      // nothing on screen to show the reinterpretation happened.
      expect(CoordinateParser.parse('100, 20'), isNull);
      expect(CoordinateParser.parse('120, 30'), isNull);
    });

    test('two letters for the same axis is a typo, not a coordinate', () {
      expect(CoordinateParser.parse('28.6 N, 77.2 N'), isNull);
      expect(CoordinateParser.parse('N 28.6 S, 77.2 E'), isNull);
    });

    test('a sign and a hemisphere letter must not contradict', () {
      expect(CoordinateParser.parse('-28.6 N, 77.2 E'), isNull);
    });
  });

  group('how a coordinate is written back', () {
    test('hemispheres rather than signs', () {
      expect(
        CoordinateParser.format(LatLng(28.6139, 77.2090)),
        '28.6139° N, 77.2090° E',
      );
    });

    test('south and west', () {
      expect(
        CoordinateParser.format(LatLng(-6.1754, -106.8272)),
        '6.1754° S, 106.8272° W',
      );
    });

    test('and it round-trips back through the parser', () {
      const original = LatLng(-33.8688, 151.2093);
      final parsed = CoordinateParser.parse(
        CoordinateParser.format(original),
      )!;

      expect(parsed.latitude, closeTo(original.latitude, 0.0001));
      expect(parsed.longitude, closeTo(original.longitude, 0.0001));
    });
  });

  group('deciding whether to search at all', () {
    test('a coordinate never reaches the network', () {
      expect(CoordinateParser.looksLikeCoordinates('28.6139, 77.2090'), isTrue);
    });

    test('a place name does', () {
      expect(CoordinateParser.looksLikeCoordinates('Delhi Airport'), isFalse);
      expect(CoordinateParser.looksLikeCoordinates('DTU'), isFalse);
    });
  });
}
