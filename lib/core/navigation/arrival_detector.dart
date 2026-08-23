/// Decides when the vehicle has actually arrived.
///
/// Passing within thirty metres of the destination at fifty kilometres an
/// hour is not arriving, it is driving past — a destination on the far side
/// of a dual carriageway is a routine example. So arrival needs proximity
/// *and* the vehicle to have settled, sustained over several fixes.
class ArrivalDetector {
  ArrivalDetector({
    this.radius = defaultRadius,
    this.stoppedSpeed = defaultStoppedSpeed,
    this.sustainedFixes = defaultSustainedFixes,
  });

  /// Metres from the destination that counts as there.
  ///
  /// Roughly the width of a building plot: close enough that the driver can
  /// see the place, far enough that a GPS fix on the wrong side of the street
  /// still counts.
  static const double defaultRadius = 40;

  /// Metres per second below which the vehicle is considered stopped.
  /// ~7 km/h — walking pace, which no moving car is at.
  static const double defaultStoppedSpeed = 2.0;

  /// How many consecutive qualifying fixes are needed.
  static const int defaultSustainedFixes = 3;

  final double radius;
  final double stoppedSpeed;
  final int sustainedFixes;

  int _consecutive = 0;
  bool _arrived = false;

  bool get hasArrived => _arrived;

  /// Feeds one observation.
  ///
  /// Returns true on the fix that first concludes arrival, so the caller
  /// announces it once.
  bool update({required double distanceToDestination, required double speed}) {
    if (_arrived) return false;

    final nearby = distanceToDestination <= radius;
    final settled = speed.isFinite && speed <= stoppedSpeed;

    if (!nearby || !settled) {
      // Leaving the radius again resets it: a car that drove through the
      // circle without stopping has not arrived.
      if (!nearby) _consecutive = 0;
      return false;
    }

    _consecutive++;

    if (_consecutive >= sustainedFixes) {
      _arrived = true;
      return true;
    }

    return false;
  }

  void reset() {
    _consecutive = 0;
    _arrived = false;
  }
}
