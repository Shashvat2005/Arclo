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

  /// The settings the most recent stream was opened with.
  ///
  /// Note what a test can and cannot read here: on the test host
  /// `LocationAccuracyMode.platformSettings` takes neither the iOS nor the
  /// Android branch, so this is a plain [LocationSettings] with no
  /// `activityType` on it. Accuracy and distance filter are visible; the
  /// activity hint is device-only.
  LocationSettings? lastSettings;

  /// Makes the next stream request throw, as a platform refusal would.
  ///
  /// Cleared once it has fired, so a test can prove both the failure and the
  /// retry that follows it.
  bool failNextStream = false;

  /// Delivers a fix to the app, as the platform would.
  void emit(Position position) => _positions.add(position);

  /// Delivers a stream error, as a GPS failure would.
  void emitError(Object error) => _positions.addError(error);

  Future<void> close() => _positions.close();

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  /// How many times the platform has been asked to prompt the user. Android
  /// keeps one result callback for this, so an overlapping second request
  /// orphans the first caller's future.
  int permissionRequests = 0;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async {
    permissionRequests++;
    // A real prompt is not instantaneous, and the gap is where an overlapping
    // second request lands.
    await Future<void>.delayed(Duration.zero);
    return permission;
  }

  /// Never answers, the way an Android provider with no fix does not answer.
  ///
  /// This is the condition that hung Arclo's splash screen: indoors, on a cold
  /// GNSS chip, or on an emulator with no location set, Android's provider
  /// holds the request open until a genuinely fresh fix arrives.
  bool hangCurrentPosition = false;

  /// What the platform has cached from earlier, if anything.
  Position? lastKnown;
  Position? currentPosition;

  /// How many times a one-shot fix has been asked for.
  int currentPositionRequests = 0;

  /// The last `timeLimit` a caller supplied, or null if it supplied none.
  Duration? lastTimeLimit;

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) {
    currentPositionRequests++;
    lastTimeLimit = locationSettings?.timeLimit;

    // Mirrors geolocator_android exactly: it applies the caller's `timeLimit`
    // and imposes nothing of its own, so a call that supplies none is
    // genuinely unbounded. Reproducing that here is the point — a fake that
    // helpfully timed out on its own would let the original bug pass.
    var pending = hangCurrentPosition
        ? Completer<Position>().future
        : Future<Position>.value(currentPosition ?? fix());

    final timeLimit = lastTimeLimit;
    if (timeLimit != null) pending = pending.timeout(timeLimit);

    return pending;
  }

  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async => lastKnown;

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    if (failNextStream) {
      failNextStream = false;
      throw const LocationServiceDisabledException();
    }

    streamRequests++;
    lastSettings = locationSettings;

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
