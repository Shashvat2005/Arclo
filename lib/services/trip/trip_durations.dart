/// Duration bookkeeping for a recording session.
///
/// Kept apart from [TripService] so the arithmetic that decides what a trip's
/// durations are can be tested without a database, and so the write path and
/// the read path in `TripAnalyzer` agree on one definition:
///
///   total   = STOP pressed - START pressed
///   stopped = total - moving
///
/// Three user-facing durations, not four. Time the user spent paused is
/// stationary time like any other, so it belongs in stopped rather than in a
/// metric of its own; it is still recorded, because it is an observation the
/// app cannot recompute later.
library;

/// Accumulates how long the user has had the current trip paused.
///
/// Both readings come from the same clock, so the total is a plain duration
/// and stays valid even though trip start and end times come from the GPS
/// clock instead.
class PauseLedger {
  Duration _total = Duration.zero;
  DateTime? _pausedAt;

  /// Time banked from pauses that have already ended.
  Duration get total => _total;

  /// Whether a pause is currently open.
  bool get isPaused => _pausedAt != null;

  /// Starts a pause. Ignored when one is already open.
  void pause(DateTime now) {
    _pausedAt ??= now;
  }

  /// Ends the open pause and banks its length. Ignored when not paused.
  void resume(DateTime now) {
    final pausedAt = _pausedAt;
    if (pausedAt == null) return;

    final length = now.difference(pausedAt);
    if (!length.isNegative) _total += length;
    _pausedAt = null;
  }

  /// Drops the open pause without banking it.
  ///
  /// Used when a trip is stopped while still paused: the trip's end point is
  /// the last fix from before the pause, so the pause lies outside
  /// [startTime, endTime] entirely. Banking it would subtract time the
  /// elapsed figure never contained.
  void discardOpenPause() {
    _pausedAt = null;
  }

  void reset() {
    _total = Duration.zero;
    _pausedAt = null;
  }
}

/// The durations written to a trip when it finishes.
class RecordedDurations {
  const RecordedDurations({
    required this.totalSeconds,
    required this.pausedSeconds,
    required this.movingSeconds,
    required this.stoppedSeconds,
  });

  /// Derives the durations from the session and whatever the GPS could
  /// classify as movement.
  factory RecordedDurations.from({
    required Duration total,
    required Duration paused,
    required double movingSeconds,
  }) {
    final totalSeconds = total.isNegative ? 0.0 : total.inMilliseconds / 1000.0;
    final pausedSeconds = paused.isNegative
        ? 0.0
        : paused.inMilliseconds / 1000.0;

    // Moving can never exceed the trip itself; a GPS clock that disagrees
    // with the session must not push stopped time negative.
    final moving = movingSeconds.isFinite
        ? _clamp(movingSeconds, 0, totalSeconds)
        : 0.0;

    // Everything else is stopped time: traffic, parking, the seconds before
    // the first fix, an outage, and any interval the user paused. That is what
    // keeps moving + stopped == total rather than quietly losing the
    // difference.
    return RecordedDurations(
      totalSeconds: totalSeconds,
      pausedSeconds: pausedSeconds,
      movingSeconds: moving,
      stoppedSeconds: _atLeastZero(totalSeconds - moving),
    );
  }

  final double totalSeconds;
  final double movingSeconds;
  final double stoppedSeconds;

  /// Time the user had the trip paused. Not shown as a metric of its own; it
  /// is already inside [stoppedSeconds].
  final double pausedSeconds;

  /// Distance over the total, so it matches the duration shown beside it.
  double averageSpeed(double distanceMetres) {
    if (totalSeconds <= 0 || !distanceMetres.isFinite) return 0;
    return distanceMetres / totalSeconds;
  }

  static double _atLeastZero(double value) => value < 0 ? 0 : value;

  static double _clamp(double value, double low, double high) {
    if (value < low) return low;
    if (value > high) return high;
    return value;
  }
}
