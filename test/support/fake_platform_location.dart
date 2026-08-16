import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

/// A geolocator with no device behind it.
///
/// Only the calls the app actually makes are implemented; anything else keeps
/// the platform interface's UnimplementedError, so a test that starts using a
/// new capability fails loudly instead of quietly returning a default.
class FakeGeolocator extends GeolocatorPlatform {
  FakeGeolocator({
    this.serviceEnabled = true,
    this.permission = LocationPermission.always,
  });

  bool serviceEnabled;
  LocationPermission permission;

  /// Fixes to push at whoever is listening.
  final StreamController<Position> _positions =
      StreamController<Position>.broadcast();

  /// How many times a position stream has been handed out. More than one live
  /// at a time would mean two competing GPS subscriptions.
  int streamRequests = 0;

  /// Currently open subscriptions, so a test can prove the stream was released.
  int activeListeners = 0;

  bool get isStreaming => activeListeners > 0;

  /// Delivers a fix to the app, as the platform would.
  void emit(Position position) => _positions.add(position);

  /// Delivers a stream error, as a GPS failure would.
  void emitError(Object error) => _positions.addError(error);

  Future<void> close() => _positions.close();

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async => permission;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async => fix();

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    streamRequests++;

    late StreamController<Position> controller;
    StreamSubscription<Position>? subscription;

    controller = StreamController<Position>(
      onListen: () {
        activeListeners++;
        subscription = _positions.stream.listen(
          controller.add,
          onError: controller.addError,
        );
      },
      onCancel: () {
        activeListeners--;
        return subscription?.cancel();
      },
    );

    return controller.stream;
  }
}

Position fix({
  double latitude = 12.9,
  double longitude = 77.5,
  double speed = 10,
  double heading = 90,
  double accuracy = 5,
  DateTime? at,
}) {
  return Position(
    latitude: latitude,
    longitude: longitude,
    timestamp: at ?? DateTime.now(),
    accuracy: accuracy,
    altitude: 100,
    altitudeAccuracy: 3,
    heading: heading,
    headingAccuracy: 5,
    speed: speed,
    speedAccuracy: 1,
  );
}

/// Silences the compass event channel so listening to it in a widget test does
/// not raise MissingPluginException.
void stubCompassChannel() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockStreamHandler(
        const EventChannel('hemanthraj/flutter_compass'),
        _SilentStreamHandler(),
      );
}

class _SilentStreamHandler extends MockStreamHandler {
  @override
  void onListen(Object? arguments, MockStreamHandlerEventSink events) {}

  @override
  void onCancel(Object? arguments) {}
}
