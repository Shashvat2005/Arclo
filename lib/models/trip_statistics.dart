class TripStatistics {

    final double totalDistance;

    final double totalDuration;

    final double movingDuration;

    final double stopDuration;

    final double averageSpeed;

    final double movingAverageSpeed;

    final double maxSpeed;

    final double maxElevation;

    final double minElevation;

    final int pointCount;

    TripStatistics({
        required this.totalDistance,
        required this.totalDuration,
        required this.movingDuration,
        required this.stopDuration,
        required this.averageSpeed,
        required this.movingAverageSpeed,
        required this.maxSpeed,
        required this.maxElevation,
        required this.minElevation,
        required this.pointCount,
    });
}