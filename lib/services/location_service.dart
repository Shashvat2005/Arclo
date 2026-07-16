import 'dart:async';
import 'dart:io';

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
    print("1");

    if (_positionSubscription != null) {
      print("Already tracking");
      return;
    }

    print("2");

    // const settings = LocationSettings(
    //   accuracy: LocationAccuracy.bestForNavigation,
    //   distanceFilter: 5,
    // );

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

    print("3");

    final stream = Geolocator.getPositionStream(
      locationSettings: settings,
    );

    print("4");

    _positionSubscription = stream.listen(
      (position) {
        print("Received position");
        _onPositionReceived(position);
      },
      onError: (e, st) {
        print("Stream error: $e");
        print(st);
      },
    );

    print("5");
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

}