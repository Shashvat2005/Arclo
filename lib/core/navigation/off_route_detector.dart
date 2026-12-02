/// Decides when the vehicle has genuinely left the route.
///
/// The whole difficulty is that GPS lies. A fix can land eighty metres into a
/// field with the car sitting squarely in its lane, and rerouting on that one
/// reading throws away a correct route, costs a request, and puts
/// "Recalculating…" on screen for no reason. So a single bad fix never
/// counts: the vehicle has to be off the line, and stay off it, across
/// several consecutive observations.
///
/// The thresholds are internal on purpose. They are the kind of number that
/// looks tunable and is not — a user who sets the tolerance to five metres
/// gets a reroute every thirty seconds and concludes the app is broken.
class OffRouteDetector {
  OffRouteDetector({
    this.tolerance = defaultTolerance,
    this.sustainedFixes = defaultSustainedFixes,
    this.accuracyAllowance = defaultAccuracyAllowance,
    this.maximumAccuracy = defaultMaximumAccuracy,
  });

  /// Metres from the route beyond which a fix counts as off it.
  ///
  /// Generous: a dual carriageway's two sides can be thirty metres apart, and
  /// an urban canyon adds more error than that on its own.
  static const double defaultTolerance = 50;

  /// How many consecutive off-route fixes before it is believed.
  ///
  /// At a typical one fix per second this is a few seconds of genuinely being
  /// somewhere else, which no amount of noise produces.
  static const int defaultSustainedFixes = 4;

  /// How much of a fix's own reported accuracy to add to the tolerance.
  ///
  /// A fix that admits to ±60 m cannot be evidence of a 55 m deviation.
  static const double defaultAccuracyAllowance = 1.0;

  /// Fixes vaguer than this are not evidence of anything.
  static const double defaultMaximumAccuracy = 100;

  final double tolerance;
  final int sustainedFixes;
  final double accuracyAllowance;
  final double maximumAccuracy;

  int _consecutive = 0;

  /// How many off-route fixes have arrived in a row.
  int get consecutiveOffRoute => _consecutive;

  /// Whether the last update concluded the vehicle is off route.
  bool get isOffRoute => _consecutive >= sustainedFixes;

  /// Feeds one observation.
  ///
  /// [deviation] is metres from the planned route; [accuracy] is the fix's
  /// own reported horizontal accuracy, where it has one.
  ///
  /// Returns true on the observation that *first* crosses the threshold, so a
  /// caller can reroute exactly once rather than on every fix afterwards.
  bool update({required double deviation, double? accuracy}) {
    // A fix too vague to place the car within a street is not evidence.
    // Neither on nor off route — the counter simply does not move, so a
    // tunnel full of bad fixes neither triggers a reroute nor clears one.
    if (!deviation.isFinite || deviation < 0) return false;
    if (accuracy != null &&
        (!accuracy.isFinite || accuracy < 0 || accuracy > maximumAccuracy)) {
      return false;
    }

    final allowance = tolerance + (accuracy ?? 0) * accuracyAllowance;

    if (deviation <= allowance) {
      _consecutive = 0;
      return false;
    }

    _consecutive++;

    // Exactly on the threshold, and only then.
    return _consecutive == sustainedFixes;
  }

  /// Forgets what it has seen, after a reroute or a new route.
  void reset() => _consecutive = 0;
}
