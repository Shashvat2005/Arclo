@Tags(['diagnostic'])
library;

import 'dart:io';

import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/services/trip/trip_analyzer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/stub_tile_cache.dart';

/// Diagnostic for a trip's duration breakdown.
///
/// Two halves:
///
///  1. A reproduction that drives the real [LocationFilter] with a realistic
///     1 Hz GPS feed and the real lifecycle timestamps, then reports where the
///     time goes.
///  2. A reader for a real `car_tracker.db`. Point it at a device or simulator
///     database to get the same table for actually recorded trips:
///
///     flutter test test/duration_diagnostic_test.dart \
///       --dart-define=TRIP_DB=/path/to/car_tracker.db
///
/// Not part of the normal suite's assertions — it prints, it does not judge.
const String dbPath = String.fromEnvironment('TRIP_DB');

String hms(Duration d) {
  final negative = d.isNegative;
  final abs = d.abs();
  final h = abs.inHours.toString().padLeft(2, '0');
  final m = (abs.inMinutes % 60).toString().padLeft(2, '0');
  final s = (abs.inSeconds % 60).toString().padLeft(2, '0');
  return '${negative ? '-' : ''}$h:$m:$s';
}

String clock(DateTime? t) =>
    t == null ? '(none)' : t.toUtc().toIso8601String().substring(11, 19);

LocationPoint fix({
  required DateTime at,
  required double metresFromOrigin,
  required double speed,
  double accuracy = 8,
}) {
  // 1 milli-degree of latitude is ~111.19 m, which is what the app's haversine
  // will read back out.
  return LocationPoint(
    latitude: metresFromOrigin / 111190.0,
    longitude: 0,
    altitude: 100,
    speed: speed,
    bearing: 0,
    accuracy: accuracy,
    verticalAccuracy: 5,
    timestamp: at,
  );
}

/// Whether the trip carries any record of having been paused.
String pauseColumn(Trip trip) {
  final map = trip.toMap();
  final paused = map['pausedDuration'];
  if (paused == null) return 'no pause data on the trip record';
  return hms(Duration(seconds: (paused as num).round()));
}

/// Prints the report the investigation asked for.
void report({
  required String title,
  required Trip trip,
  required List<LocationPoint> stored,
  List<LocationPoint> rawStream = const [],
}) {
  final analysis = const TripAnalyzer().analyze(trip: trip, route: stored);

  final a = (trip.startTime != null && trip.endTime != null)
      ? trip.endTime!.difference(trip.startTime!)
      : Duration.zero;
  final b = stored.length < 2
      ? Duration.zero
      : stored.last.timestamp.difference(stored.first.timestamp);
  final c = analysis.totalDuration;
  final d = analysis.movingDuration + analysis.stoppedDuration;

  stdout.writeln('');
  stdout.writeln('=' * 62);
  stdout.writeln(title);
  stdout.writeln('=' * 62);
  stdout.writeln('trip name              : ${trip.name}');
  stdout.writeln('startTime              : ${clock(trip.startTime)}');
  stdout.writeln('endTime                : ${clock(trip.endTime)}');
  stdout.writeln('stored points          : ${stored.length}');
  if (rawStream.isNotEmpty) {
    stdout.writeln('raw stream points      : ${rawStream.length}');
    stdout.writeln(
      'rejected by filter     : ${rawStream.length - stored.length}',
    );
  }
  stdout.writeln(
    'firstPoint             : '
    '${stored.isEmpty ? '(none)' : clock(stored.first.timestamp)}',
  );
  stdout.writeln(
    'lastPoint              : '
    '${stored.isEmpty ? '(none)' : clock(stored.last.timestamp)}',
  );
  stdout.writeln('');
  stdout.writeln('A  endTime - startTime  : ${hms(a)}');
  stdout.writeln('B  point span           : ${hms(b)}');
  stdout.writeln('C  totalDuration        : ${hms(c)}');
  stdout.writeln('D  moving + stopped     : ${hms(d)}');
  stdout.writeln('');
  stdout.writeln('totalDuration          : ${hms(analysis.totalDuration)}');
  stdout.writeln('movingDuration         : ${hms(analysis.movingDuration)}');
  stdout.writeln('stoppedDuration        : ${hms(analysis.stoppedDuration)}');
  stdout.writeln('');
  stdout.writeln('session - total        : ${hms(a - c)}');
  stdout.writeln('total - (moving+stop)  : ${hms(c - d)}');
  if (stored.isNotEmpty && trip.startTime != null) {
    stdout.writeln(
      'head gap start->first  : '
      '${hms(stored.first.timestamp.difference(trip.startTime!))}',
    );
  }
  if (stored.isNotEmpty && trip.endTime != null) {
    stdout.writeln(
      'tail gap last->end     : '
      '${hms(trip.endTime!.difference(stored.last.timestamp))}',
    );
  }

  // Sampling gaps, which are what a point-span model silently swallows.
  final gaps = <Duration>[];
  for (var i = 1; i < stored.length; i++) {
    final gap = stored[i].timestamp.difference(stored[i - 1].timestamp);
    if (gap > const Duration(seconds: 30)) gaps.add(gap);
  }
  stdout.writeln(
    'GPS gaps > 30s         : ${gaps.length}'
    '${gaps.isEmpty ? '' : ' (${gaps.map(hms).join(', ')})'}',
  );
  stdout.writeln('pause events persisted : ${pauseColumn(trip)}');
}

void main() {
  // Lets a map actually build: the default provider now draws, and
  // flutter_map's tile cache asks path_provider for a directory.
  stubTileCache('duration_diagnostic');

  group('reproduction through the real pipeline', () {
    test('continuous, never-paused drive', () {
      // Lifecycle, matching HomeScreen exactly:
      //   * startTime  = the one-shot fix taken when START is pressed
      //   * the stream starts a moment later
      //   * endTime    = the newest RAW point when finishTrip runs, which is
      //                  after the trip-name dialog has been dismissed
      final start = DateTime.utc(2026, 8, 14, 10, 0, 0);
      final startFix = fix(at: start, metresFromOrigin: 0, speed: 0);

      final raw = <LocationPoint>[];
      var metres = 0.0;

      // 1 Hz for a 60 minute session: 2 min idling before pulling out, 55 min
      // driving at ~13 m/s, then parked for 3 minutes before STOP is pressed.
      for (var second = 4; second <= 3600 + 45; second++) {
        final driving = second >= 120 && second < 3420;
        final speed = driving ? 13.0 : 0.0;
        if (driving) metres += speed;
        raw.add(
          fix(
            at: start.add(Duration(seconds: second)),
            metresFromOrigin: metres,
            speed: speed,
          ),
        );
      }

      // STOP pressed at 11:00:00, name dialog dismissed 45s later. The stream
      // is only cancelled after the dialog, so _currentPoint keeps advancing.
      final endPoint = raw.last;

      final filter = LocationFilter();
      final stored = <LocationPoint>[];
      for (final point in raw) {
        final result = filter.process(point);
        if (result.accepted) stored.add(result.point!);
      }

      final trip = Trip(
        name: 'Continuous drive, no pause',
        vehicleId: 1,
        startTime: startFix.timestamp,
        endTime: endPoint.timestamp,
        createdAt: start,
        startLatitude: startFix.latitude,
        startLongitude: startFix.longitude,
      );

      report(
        title: 'REPRO: 60 minute drive, START -> STOP, never paused',
        trip: trip,
        stored: stored,
        rawStream: raw,
      );

      // The same drive with the end fix captured when STOP was pressed rather
      // than after the naming dialog was dismissed.
      report(
        title: 'REPRO: same drive, end captured at the STOP press',
        trip: trip.copyWith(endTime: start.add(const Duration(seconds: 3600))),
        stored: stored,
        rawStream: raw,
      );
    });

    test('driving through a GPS outage', () {
      final start = DateTime.utc(2026, 8, 14, 14, 0, 0);
      final startFix = fix(at: start, metresFromOrigin: 0, speed: 0);

      final raw = <LocationPoint>[];
      var metres = 0.0;
      for (var second = 2; second <= 1800; second++) {
        // Tunnel: no fixes at all between minute 10 and minute 20, but the car
        // keeps moving the whole time.
        final inOutage = second >= 600 && second < 1200;
        metres += 13.0;
        if (inOutage) continue;
        raw.add(
          fix(
            at: start.add(Duration(seconds: second)),
            metresFromOrigin: metres,
            speed: 13.0,
          ),
        );
      }

      final filter = LocationFilter();
      final stored = <LocationPoint>[];
      for (final point in raw) {
        final result = filter.process(point);
        if (result.accepted) stored.add(result.point!);
      }

      report(
        title: 'REPRO: 30 minute drive with a 10 minute GPS outage',
        trip: Trip(
          name: 'Tunnel drive',
          vehicleId: 1,
          startTime: startFix.timestamp,
          endTime: raw.last.timestamp,
          createdAt: start,
          startLatitude: 0,
          startLongitude: 0,
        ),
        stored: stored,
        rawStream: raw,
      );
    });
  });

  group('real database', () {
    test('report every finished trip', () async {
      if (dbPath.isEmpty) {
        stdout.writeln(
          '\n[skipped] no TRIP_DB supplied. Re-run with '
          '--dart-define=TRIP_DB=/path/to/car_tracker.db to report on real '
          'recorded trips.',
        );
        return;
      }
      if (!File(dbPath).existsSync()) {
        fail('TRIP_DB does not exist: $dbPath');
      }

      sqfliteFfiInit();
      final db = await databaseFactoryFfi.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(readOnly: true),
      );

      final rows = await db.query('Trips', orderBy: 'id');
      stdout.writeln('\n${rows.length} trip(s) in $dbPath');

      for (final row in rows) {
        final id = row['id'] as int;
        final points = await db.query(
          'LocationPoints',
          where: 'tripId = ?',
          whereArgs: [id],
          orderBy: 'timestamp',
        );

        report(
          title: 'REAL TRIP #$id',
          trip: Trip.fromMap(row),
          stored: points.map(LocationPoint.fromMap).toList(),
        );
      }

      await db.close();
    });
  });
}
