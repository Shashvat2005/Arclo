import 'dart:async';
import 'dart:io';

import 'package:car_tracker/services/permission_service.dart';
import 'package:geolocator/geolocator.dart';

import '../models/location_point.dart';

class LocationService {
  StreamSubscription<Position>? _positionSubscription;

  final StreamController<LocationPoint> _controller =
      StreamController<LocationPoint>.broadcast();

  /// Stream of location updates.
  Stream<LocationPoint> get stream => _controller.stream;

  /// Starts listening to GPS updates.
  Future<void> startTracking() async {
    if (_positionSubscription != null) {
      return;
    }

    LocationSettings settings;

    if (Platform.isAndroid) {
      settings = AndroidSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 1),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Car Tracker',
          notificationText: 'Tracking your trip',
        ),
      );
    } else if (Platform.isIOS) {
      settings = AppleSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
        pauseLocationUpdatesAutomatically: false,
        activityType: ActivityType.automotiveNavigation,
      );
    } else {
      settings = const LocationSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
      );
    }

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
