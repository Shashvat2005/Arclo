import 'package:car_tracker/core/location/accuracy_mode.dart';
import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/database/database_constants.dart';
import 'package:car_tracker/database/database_helper.dart';
import 'package:car_tracker/models/trip_leg.dart';
import 'package:car_tracker/services/trip/stop_detector.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sqflite/sqflite.dart';

/// Independent recording thresholds, stored in metres or metres per second.
enum TrackingParameter {
  maxAccuracy('filter_max_accuracy_metres', 20, 5, 100, 1),
  minMovement('filter_min_movement_metres', 5, 1, 50, 1),
  maxSpeed('filter_max_speed_mps', 70, 8, 110, 1),
  jumpTolerance('filter_jump_tolerance_mps', 5, 0, 15, 0.5),
  stationarySpeed('stop_stationary_speed_mps', 0.5, 0.1, 0.7, 0.1),
  movingSpeed('stop_moving_speed_mps', 1.5, 0.8, 5, 0.1),
  stopDrift('stop_drift_metres', 15, 5, 60, 1),
  courseSpeed('course_min_speed_mps', 2, 0.5, 5, 0.1);

  const TrackingParameter(
    this.key,
    this.defaultValue,
    this.minimum,
    this.maximum,
    this.step,
  );

  final String key;
  final double defaultValue;
  final double minimum;
  final double maximum;
  final double step;

  double normalize(double value) =>
      value.isFinite ? value.clamp(minimum, maximum) : defaultValue;
}

/// Named starting points for the editable movement settings.
enum TrackingPreset {
  walk(
    'Walk',
    'Records shorter movements at walking pace.',
    ActivityType.fitness,
    LocationAccuracyMode.balanced,
    Duration(minutes: 1),
    {
      TrackingParameter.maxAccuracy: 15,
      TrackingParameter.minMovement: 3,
      TrackingParameter.maxSpeed: 8,
      TrackingParameter.jumpTolerance: 1.5,
      TrackingParameter.stationarySpeed: 0.3,
      TrackingParameter.movingSpeed: 0.8,
      TrackingParameter.stopDrift: 10,
      TrackingParameter.courseSpeed: 0.7,
    },
  ),
  car(
    'Car',
    'Tuned for road speeds and driving stops.',
    ActivityType.automotiveNavigation,
    LocationAccuracyMode.defaultMode,
    StopDetector.defaultMinimumStopDuration,
    {},
  ),
  custom(
    'Custom',
    'Keep your current tracking settings.',
    null,
    null,
    null,
    {},
  );

  const TrackingPreset(
    this.label,
    this.description,
    this._activity,
    this._accuracy,
    this._stopThreshold,
    this._overrides,
  );

  final String label;
  final String description;
  final ActivityType? _activity;
  final LocationAccuracyMode? _accuracy;
  final Duration? _stopThreshold;
  final Map<TrackingParameter, double> _overrides;

  double _valueFor(TrackingParameter parameter) =>
      _overrides[parameter] ?? parameter.defaultValue;
}

class TrackingProfile {
  const TrackingProfile({
    required this.accuracy,
    required this.activity,
    required this.filter,
    required this.stopThreshold,
    required this.stationarySpeed,
    required this.movingSpeed,
    required this.stopDrift,
    required this.courseSpeed,
  });

  final LocationAccuracyMode accuracy;
  final ActivityType activity;
  final FilterSettings filter;
  final Duration stopThreshold;
  final double stationarySpeed;
  final double movingSpeed;
  final double stopDrift;
  final double courseSpeed;
}

/// The tracking preferences that change how a trip is recorded.
///
/// Values are cached after the first read so the recording pipeline can ask
/// for them on a location update without waiting on SQLite. Writes update the
/// cache and the database together.
class TrackingSettingsService extends ChangeNotifier {
  TrackingSettingsService._();

  static final TrackingSettingsService instance = TrackingSettingsService._();

  static const String stopThresholdKey = 'stop_threshold_seconds';
  static const String accuracyModeKey = 'location_accuracy_mode';
  static const String _activityKey = 'gps_activity_hint';
  static const String _presetKey = 'tracking_preset';

  Duration? _stopThreshold;
  LocationAccuracyMode? _accuracyMode;
  Map<TrackingParameter, double> _tuning = const {};
  bool _tuningLoaded = false;
  ActivityType _activityType = ActivityType.automotiveNavigation;
  TrackingPreset? _preset;
  int _editRevision = 0;

  ActivityType get cachedActivityType => _activityType;

  double cachedTuning(TrackingParameter parameter) =>
      _tuning[parameter] ?? parameter.defaultValue;

  TrackingPreset get cachedPreset {
    if (_preset != null) return _preset!;
    // Older settings inferred the preset from the movement parameters.
    for (final preset in TrackingPreset.values) {
      if (_activityType == preset._activity &&
          TrackingParameter.values
              .where((parameter) => parameter != TrackingParameter.maxAccuracy)
              .every(
                (parameter) =>
                    (cachedTuning(parameter) - preset._valueFor(parameter))
                        .abs() <
                    0.000001,
              )) {
        return preset;
      }
    }
    return TrackingPreset.custom;
  }

  /// Updates the recording cache together and persists it as one batch.
  Future<void> applyPreset(TrackingPreset preset) async {
    _preset = preset;
    final activity = preset._activity;
    if (activity == null) {
      final save = _write(_presetKey, preset.name);
      notifyListeners();
      await save;
      return;
    }
    final tuning = {
      for (final parameter in TrackingParameter.values)
        parameter: parameter.normalize(preset._valueFor(parameter)),
    };
    final accuracy = preset._accuracy!;
    final stopThreshold = preset._stopThreshold!;
    _tuning = tuning;
    _tuningLoaded = true;
    _activityType = activity;
    _accuracyMode = accuracy;
    _stopThreshold = stopThreshold;
    final save = _writeValues({
      for (final entry in tuning.entries) entry.key.key: entry.value.toString(),
      _activityKey: activity.name,
      accuracyModeKey: accuracy.name,
      stopThresholdKey: stopThreshold.inSeconds.toString(),
      _presetKey: preset.name,
    });
    notifyListeners();
    await save;
  }

  /// Last known threshold without touching the database.
  ///
  /// Falls back to the default until [loadStopThreshold] has run, so a
  /// recording that starts before the settings load still behaves sensibly.
  Duration get cachedStopThreshold =>
      _stopThreshold ?? StopDetector.defaultMinimumStopDuration;

  LocationAccuracyMode get cachedAccuracyMode =>
      _accuracyMode ?? LocationAccuracyMode.defaultMode;

  /// Which stored observations contribute to the drawn route and its statistics.
  FilterSettings get cachedFilterSettings => FilterSettings(
    maxAccuracy: cachedTuning(TrackingParameter.maxAccuracy),
    minMovementDistance: cachedTuning(TrackingParameter.minMovement),
    maxSpeed: cachedTuning(TrackingParameter.maxSpeed),
    impliedSpeedSlack: cachedTuning(TrackingParameter.jumpTolerance),
  );

  /// Leg profiles affect only the recording. They never rewrite Settings.
  TrackingProfile profileFor(TravelMode? mode) {
    final preset = switch (mode) {
      TravelMode.walk => TrackingPreset.walk,
      TravelMode.car when cachedPreset == TrackingPreset.walk =>
        TrackingPreset.car,
      _ => null,
    };
    if (mode == TravelMode.train) {
      return TrackingProfile(
        accuracy: LocationAccuracyMode.balanced,
        activity: ActivityType.otherNavigation,
        filter: const FilterSettings(
          maxAccuracy: 45,
          minMovementDistance: 12,
          maxSpeed: 110,
          impliedSpeedSlack: 10,
        ),
        stopThreshold: const Duration(minutes: 2),
        stationarySpeed: 0.6,
        movingSpeed: 2,
        stopDrift: 25,
        courseSpeed: 2,
      );
    }
    double tuning(TrackingParameter parameter) =>
        preset?._valueFor(parameter) ?? cachedTuning(parameter);
    return TrackingProfile(
      accuracy: preset?._accuracy ?? cachedAccuracyMode,
      activity: preset?._activity ?? cachedActivityType,
      filter: preset == null
          ? cachedFilterSettings
          : FilterSettings(
              maxAccuracy: tuning(TrackingParameter.maxAccuracy),
              minMovementDistance: tuning(TrackingParameter.minMovement),
              maxSpeed: tuning(TrackingParameter.maxSpeed),
              impliedSpeedSlack: tuning(TrackingParameter.jumpTolerance),
            ),
      stopThreshold: preset?._stopThreshold ?? cachedStopThreshold,
      stationarySpeed: tuning(TrackingParameter.stationarySpeed),
      movingSpeed: tuning(TrackingParameter.movingSpeed),
      stopDrift: tuning(TrackingParameter.stopDrift),
      courseSpeed: tuning(TrackingParameter.courseSpeed),
    );
  }

  Future<FilterSettings> loadFilterSettings() async {
    final revision = _editRevision;
    final values = await _readValues([
      for (final parameter in TrackingParameter.values) parameter.key,
      _activityKey,
      _presetKey,
    ]);
    if (revision != _editRevision) return cachedFilterSettings;
    _preset = TrackingPreset.values.asNameMap()[values[_presetKey]];
    _activityType = ActivityType.values.firstWhere(
      (type) => type.name == values[_activityKey],
      orElse: () => ActivityType.automotiveNavigation,
    );
    _tuning = {
      for (final parameter in TrackingParameter.values)
        parameter: parameter.normalize(
          double.tryParse(values[parameter.key] ?? '') ??
              parameter.defaultValue,
        ),
    };
    _tuningLoaded = true;
    return cachedFilterSettings;
  }

  Future<void> saveTuning(TrackingParameter parameter, double value) async {
    final normalized = parameter.normalize(value);
    final changed = (cachedTuning(parameter) - normalized).abs() > 0.000001;
    _tuning = {..._tuning, parameter: normalized};
    await _saveEdit(parameter.key, normalized.toString(), changed: changed);
  }

  Future<void> saveActivityType(ActivityType activityType) async {
    final changed = _activityType != activityType;
    _activityType = activityType;
    await _saveEdit(_activityKey, activityType.name, changed: changed);
  }

  Future<void> saveFilterSettings({
    double? maxAccuracy,
    double? minMovementDistance,
  }) async {
    if (maxAccuracy != null) {
      await saveTuning(TrackingParameter.maxAccuracy, maxAccuracy);
    }
    if (minMovementDistance != null) {
      await saveTuning(TrackingParameter.minMovement, minMovementDistance);
    }
  }

  Future<void> resetFilterSettings() async {
    for (final parameter in [
      TrackingParameter.maxAccuracy,
      TrackingParameter.minMovement,
      TrackingParameter.maxSpeed,
      TrackingParameter.jumpTolerance,
    ]) {
      await saveTuning(parameter, parameter.defaultValue);
    }
  }

  bool get isLoaded =>
      _stopThreshold != null && _accuracyMode != null && _tuningLoaded;

  Future<Duration> loadStopThreshold() async {
    final revision = _editRevision;
    final stored = await _read(stopThresholdKey);
    if (revision != _editRevision) return cachedStopThreshold;
    final seconds = int.tryParse(stored ?? '');

    _stopThreshold = seconds == null
        ? StopDetector.defaultMinimumStopDuration
        : clampThreshold(Duration(seconds: seconds));

    return _stopThreshold!;
  }

  Future<void> saveStopThreshold(Duration threshold) async {
    final clamped = clampThreshold(threshold);
    final changed = cachedStopThreshold.inSeconds != clamped.inSeconds;
    _stopThreshold = clamped;
    await _saveEdit(
      stopThresholdKey,
      clamped.inSeconds.toString(),
      changed: changed,
    );
  }

  Future<LocationAccuracyMode> loadAccuracyMode() async {
    final revision = _editRevision;
    final stored = await _read(accuracyModeKey);
    if (revision != _editRevision) return cachedAccuracyMode;
    _accuracyMode = LocationAccuracyMode.fromName(stored);
    return _accuracyMode!;
  }

  Future<void> saveAccuracyMode(LocationAccuracyMode mode) async {
    final changed = cachedAccuracyMode != mode;
    _accuracyMode = mode;
    await _saveEdit(accuracyModeKey, mode.name, changed: changed);
  }

  Future<void> _saveEdit(String key, String value, {required bool changed}) {
    if (!changed) return _write(key, value);
    _preset = TrackingPreset.custom;
    final save = _writeValues({
      key: value,
      _presetKey: TrackingPreset.custom.name,
    });
    notifyListeners();
    return save;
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
  Future<String?> _read(String key) async => (await _readValues([key]))[key];

  Future<Map<String, String>> _readValues(List<String> keys) async {
    try {
      final database = await DatabaseHelper.instance.database;
      final placeholders = List.filled(keys.length, '?').join(', ');
      final rows = await database.query(
        DatabaseConstants.appSettingsTable,
        columns: ['settingKey', 'settingValue'],
        where: 'settingKey IN ($placeholders)',
        whereArgs: keys,
      );
      return {
        for (final row in rows)
          row['settingKey'] as String: row['settingValue'] as String,
      };
    } catch (e) {
      debugPrint('Could not read tracking settings: $e');
      return const {};
    }
  }

  /// Writes a setting. The in-memory cache is already updated by the caller,
  /// so a store that is unavailable costs the preference at next launch
  /// rather than taking down the screen that changed it.
  Future<void> _write(String key, String value) => _writeValues({key: value});

  Future<void> _writeValues(Map<String, String> values) async {
    // Reads already in flight must not replace the newer settings in memory.
    _editRevision++;
    try {
      final database = await DatabaseHelper.instance.database;
      final batch = database.batch();
      for (final entry in values.entries) {
        batch.insert(
          DatabaseConstants.appSettingsTable,
          {'settingKey': entry.key, 'settingValue': entry.value},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    } catch (e) {
      debugPrint('Could not save tracking settings: $e');
    }
  }
}
