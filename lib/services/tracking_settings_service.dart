import 'package:car_tracker/core/location/accuracy_mode.dart';
import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/database/database_helper.dart';
import 'package:car_tracker/services/trip/stop_detector.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

/// The tracking preferences that change how a trip is recorded.
///
/// Values are cached after the first read so the recording pipeline can ask
/// for them on a location update without waiting on SQLite. Writes update the
/// cache and the database together.
class TrackingSettingsService {
  TrackingSettingsService._();

  static final TrackingSettingsService instance = TrackingSettingsService._();

  static const String stopThresholdKey = 'stop_threshold_seconds';
  static const String accuracyModeKey = 'location_accuracy_mode';

  Duration? _stopThreshold;
  LocationAccuracyMode? _accuracyMode;

  /// Last known threshold without touching the database.
  ///
  /// Falls back to the default until [loadStopThreshold] has run, so a
  /// recording that starts before the settings load still behaves sensibly.
  Duration get cachedStopThreshold =>
      _stopThreshold ?? StopDetector.defaultMinimumStopDuration;

  LocationAccuracyMode get cachedAccuracyMode =>
      _accuracyMode ?? LocationAccuracyMode.defaultMode;

  /// Whether both values have actually been read.
  ///
  /// Lets a screen tell "the stored value is 2 minutes" apart from "2 minutes
  /// is the default and nothing has been read yet", so it can show a real
  /// value immediately instead of an em-dash it does not need.
  bool get isLoaded => _stopThreshold != null && _accuracyMode != null;

  Future<Duration> loadStopThreshold() async {
    final stored = await _read(stopThresholdKey);
    final seconds = int.tryParse(stored ?? '');

    _stopThreshold = seconds == null
        ? StopDetector.defaultMinimumStopDuration
        : clampThreshold(Duration(seconds: seconds));

    return _stopThreshold!;
  }

  Future<void> saveStopThreshold(Duration threshold) async {
    final clamped = clampThreshold(threshold);
    _stopThreshold = clamped;
    await _write(stopThresholdKey, clamped.inSeconds.toString());
  }

  Future<LocationAccuracyMode> loadAccuracyMode() async {
    _accuracyMode = LocationAccuracyMode.fromName(await _read(accuracyModeKey));
    return _accuracyMode!;
  }

  Future<void> saveAccuracyMode(LocationAccuracyMode mode) async {
    _accuracyMode = mode;
    await _write(accuracyModeKey, mode.name);
  }

  /// Keeps a stored or user-entered threshold inside the supported range.
  ///
  /// A zero or near-zero threshold would turn every red light into a stop,
  /// which is the thing the threshold exists to prevent.
  static Duration clampThreshold(Duration threshold) {
    if (threshold < StopDetector.minimumConfigurable) {
      return StopDetector.minimumConfigurable;
    }
    if (threshold > StopDetector.maximumConfigurable) {
      return StopDetector.maximumConfigurable;
    }
    return threshold;
  }

  /// The steps the Settings slider moves through.
  ///
  /// Deliberately uneven: 30 seconds either side of a minute is the difference
  /// between catching a red light and not, while 30 seconds either side of
  /// forty minutes is noise. Fine near the bottom, coarse near the top.
  static final List<Duration> options = List.unmodifiable([
    // 30 s to 5 min, in 30 s steps.
    for (var s = 30; s <= 300; s += 30) Duration(seconds: s),
    // 5 to 15 min, in 1 min steps.
    for (var m = 6; m <= 15; m++) Duration(minutes: m),
    // 15 to 60 min, in 5 min steps.
    for (var m = 20; m <= 60; m += 5) Duration(minutes: m),
  ]);

  /// The step nearest to [threshold], so a stored value that predates a change
  /// to the steps still lands on one.
  static int indexOf(Duration threshold) {
    final clamped = clampThreshold(threshold);

    var best = 0;
    var bestGap = (options.first - clamped).abs();
    for (var i = 1; i < options.length; i++) {
      final gap = (options[i] - clamped).abs();
      if (gap < bestGap) {
        best = i;
        bestGap = gap;
      }
    }
    return best;
  }

  /// "30 sec", "1 min 30 sec", "2 min", "1 hr", "1 hr 30 min".
  ///
  /// Never seconds past a minute or minutes past an hour, because nobody
  /// reads a threshold as 3600 seconds.
  static String describe(Duration threshold) {
    final hours = threshold.inHours;
    final minutes = threshold.inMinutes.remainder(60);
    final seconds = threshold.inSeconds.remainder(60);

    if (hours > 0) {
      return minutes == 0 ? '$hours hr' : '$hours hr $minutes min';
    }
    if (minutes > 0) {
      return seconds == 0 ? '$minutes min' : '$minutes min $seconds sec';
    }
    return '$seconds sec';
  }

  /// Reads a setting, falling back to null if the store is unavailable.
  ///
  /// A preference that cannot be read is not worth failing a screen over: the
  /// caller substitutes the default and recording continues.
  Future<String?> _read(String key) async {
    try {
      final database = await DatabaseHelper.instance.database;
      final rows = await database.query(
        DatabaseConstants.appSettingsTable,
        columns: ['settingValue'],
        where: 'settingKey = ?',
        whereArgs: [key],
        limit: 1,
      );

      return rows.isEmpty ? null : rows.first['settingValue'] as String?;
    } catch (e) {
      debugPrint('Could not read tracking setting $key: $e');
      return null;
    }
  }

  /// Writes a setting. The in-memory cache is already updated by the caller,
  /// so a store that is unavailable costs the preference at next launch
  /// rather than taking down the screen that changed it.
  Future<void> _write(String key, String value) async {
    try {
      final database = await DatabaseHelper.instance.database;
      await database.insert(
        DatabaseConstants.appSettingsTable,
        {'settingKey': key, 'settingValue': value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      debugPrint('Could not save tracking setting $key: $e');
    }
  }
}
