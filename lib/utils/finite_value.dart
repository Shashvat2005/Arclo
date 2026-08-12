class FiniteValue {
  const FiniteValue._();

  static double doubleValue(
    num? value, {
    double fallback = 0.0,
    double? min,
    double? max,
  }) {
    final candidate = value?.toDouble();
    if (candidate == null || !candidate.isFinite) {
      return fallback;
    }

    var result = candidate;
    if (min != null && result < min) {
      result = min;
    }
    if (max != null && result > max) {
      result = max;
    }
    return result;
  }

  static bool isFiniteNumber(num? value) => value?.toDouble().isFinite ?? false;
}
