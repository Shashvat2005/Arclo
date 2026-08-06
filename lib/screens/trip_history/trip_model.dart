// lib/screens/trip_history/trip_model.dart

class Trip {
  final String title;
  final String date;
  final String time;
  final double distance; // km
  final String drivingTime; // e.g., "2h 18m"
  final double avgSpeed; // km/h
  final double maxSpeed;

  const Trip({
    required this.title,
    required this.date,
    required this.time,
    required this.distance,
    required this.drivingTime,
    required this.avgSpeed,
    required this.maxSpeed,
  });
}