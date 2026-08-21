import 'dart:async';
import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/services/permission_service.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:geolocator/geolocator.dart';

import '../models/location_point.dart';

class LocationService {
  StreamSubscription<Position>? _positionSubscription;

  final StreamController<LocationPoint> _controller =
      StreamController<LocationPoint>.broadcast();

  /// Stream of location updates.
  Stream<LocationPoint> get stream => _controller.stream;

  /// Starts listening to GPS updates.
  ///
  /// The platform configuration comes from the user's accuracy mode, plus the
  /// activity hint for how they are travelling. Note what it does not do: it
  /// never asks for a particular satellite constellation, because Core
  /// Location computes the GNSS solution itself and exposes no way to choose
  /// between GPS, GLONASS, Galileo and the rest.
  ///
  /// Still exactly one stream. [travelMode] configures the one that is opened;
  /// it never opens another.
  Future<void> startTracking({
    TravelMode travelMode = TravelMode.defaultMode,
  }) async {
    if (_positionSubscription != null) {
      return;
    }

    final settings = TrackingSettingsService.instance.cachedAccuracyMode
        .platformSettings(activityType: travelMode.profile.activityType);

    final stream = Geolocator.getPositionStream(locationSettings: settings);

    _positionSubscription = stream.listen(
      _onPositionReceived,
      onError: (Object error, StackTrace stackTrace) {
        _controller.addError(error, stackTrace);
      },
    );
  }

  /// Stops listening to GPS updates.
  Future<void> stopTracking() async {
    await _positionSubscription?.cancel();
    _positionSubscription = null;
  }

  /// Releases resources.
  Future<void> dispose() async {
    await stopTracking();
    await _controller.close();
  }

  /// Converts Position into our own model.
  void _onPositionReceived(Position position) {
    final point = LocationPoint(
      latitude: position.latitude,
      longitude: position.longitude,
      altitude: position.altitude,
      speed: position.speed,
      bearing: position.heading,
      accuracy: position.accuracy,
      verticalAccuracy: position.altitudeAccuracy,
      speedAccuracy: position.speedAccuracy,
      timestamp: position.timestamp,
    );

    _controller.add(point);
  }

  Future<LocationPoint?> getCurrentLocation() async {
    final ready = await PermissionService().prepareForTracking();

    if (!ready) {
      return null;
    }

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.best),
    );

    return LocationPoint(
      latitude: position.latitude,
      longitude: position.longitude,
      altitude: position.altitude,
      speed: position.speed,
      bearing: position.heading,
      accuracy: position.accuracy,
      verticalAccuracy: position.altitudeAccuracy,
      speedAccuracy: position.speedAccuracy,
      timestamp: position.timestamp,
    );
  }
}
