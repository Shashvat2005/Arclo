import 'package:car_tracker/models/location_point.dart';

/// Bounds platform clock skew at the time a fix enters the recorder.
abstract final class RecordingTimestamp {
  static const futureTolerance = Duration(seconds: 2);

  static LocationPoint? normalize(LocationPoint fix, DateTime receivedAt) {
    final ahead = fix.timestamp.difference(receivedAt);
    if (ahead > futureTolerance) return null;

    // Use receipt time for small clock differences so the next normal fix
    // can advance every consumer's timestamp.
    return ahead > Duration.zero ? fix.copyWith(timestamp: receivedAt) : fix;
  }
}
