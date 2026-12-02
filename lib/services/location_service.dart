import 'dart:async';
import 'package:car_tracker/core/location/accuracy_mode.dart';
import 'package:car_tracker/models/trip_leg.dart';
import 'package:car_tracker/services/permission_service.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:geolocator/geolocator.dart';

import '../models/location_point.dart';

/// Why the location stream is open.
///
/// The same stream serves both, and only the platform configuration differs —
/// which is the whole point of naming them. A recording cannot afford to miss
/// a fix; a marker on an idle map cannot afford to hold the GPS at navigation
/// accuracy while the phone sits in a pocket.
enum LocationPurpose {
  /// Keeping the map's own-vehicle marker current while nothing is being
  /// recorded.
  live,

  /// Recording a trip.
  recording,
}

class LocationService {
  StreamSubscription<Position>? _positionSubscription;

  final StreamController<LocationPoint> _controller =
      StreamController<LocationPoint>.broadcast();

  LocationPurpose? _purpose;
  TravelMode? _recordingMode;
  Future<void> _streamChange = Future.value();

  /// Stream of location updates.
  Stream<LocationPoint> get stream => _controller.stream;

  /// What the open stream is for, or null when nothing is open.
  LocationPurpose? get purpose => _purpose;

  /// Starts, or upgrades to, the recording configuration.
  ///
  /// The platform configuration comes from the user's accuracy mode. Note what
  /// it does not do: it never asks for a particular satellite constellation,
  /// because the platform computes the GNSS solution itself and exposes no way
  /// to choose between GPS, GLONASS, Galileo and the rest.
  ///
  /// Exactly one stream, for the life of the app.
  Future<void> startTracking({TravelMode? mode}) =>
      _changeStream(() => _open(LocationPurpose.recording, mode: mode));

  Future<void> reconnectTracking({TravelMode? mode}) => _changeStream(
    () => _open(LocationPurpose.recording, reconnect: true, mode: mode),
  );

  /// Starts, or drops back to, the idle configuration.
  ///
  /// Called when the map wants to keep showing where the user is without a
  /// trip running. Safe to call while recording is in progress only in the
  /// sense that it will genuinely downgrade the sensor — callers decide
  /// whether that is what they want.
  Future<void> startLiveUpdates() =>
      _changeStream(() => _open(LocationPurpose.live));

  Future<void> _changeStream(Future<void> Function() change) {
    final operation = _streamChange.then((_) => change());
    _streamChange = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  /// Opens the platform stream, replacing one already open if the
  /// configuration has changed.
  ///
  /// Replacing rather than layering matters: `getPositionStream` hands out a
  /// new platform subscription every time, and two of them means two sets of
  /// fixes for the same journey and twice the drain. The consumer-facing
  /// broadcast stream is untouched by the swap, so nobody has to resubscribe
  /// when a recording starts or ends.
  Future<void> _open(
    LocationPurpose purpose, {
    bool reconnect = false,
    TravelMode? mode,
  }) async {
    if (!reconnect &&
        _positionSubscription != null &&
        _purpose == purpose &&
        _recordingMode == mode) {
      return;
    }

    // Built before the old stream is torn down, so a configuration this build
    // cannot express fails without having cost the caller the stream it had.
    final profile = TrackingSettingsService.instance.profileFor(mode);
    final settings = switch (purpose) {
      LocationPurpose.recording => profile.accuracy.platformSettings(
        activityType: profile.activity,
      ),
      LocationPurpose.live => LocationAccuracyMode.liveSettings(
        activityType: ActivityType.automotiveNavigation,
      ),
    };

    await _positionSubscription?.cancel();
    _positionSubscription = null;

    // Nothing is open from here until the new stream is listening, and the
    // state says so rather than optimistically naming the configuration that
    // was asked for. A caller whose open throws has to be able to see that the
    // recording now has no sensor behind it.
    _purpose = null;

    final stream = Geolocator.getPositionStream(locationSettings: settings);

    late final StreamSubscription<Position> subscription;
    subscription = stream.listen(
      _onPositionReceived,
      onError: (Object error, StackTrace stackTrace) {
        _controller.addError(error, stackTrace);
      },
      onDone: () {
        if (!identical(_positionSubscription, subscription)) return;
        _positionSubscription = null;
        _purpose = null;
        _controller.addError(StateError('Location stream closed'));
      },
    );
    _positionSubscription = subscription;

    // Recorded only once there is something to record.
    _purpose = purpose;
    _recordingMode = mode;
  }

  /// Stops listening to GPS updates.
  Future<void> stopTracking() => _changeStream(() async {
    await _positionSubscription?.cancel();
    _positionSubscription = null;
    _purpose = null;
  });

  /// Releases resources.
  Future<void> dispose() async {
    await stopTracking();
    await _controller.close();
  }

  /// Converts Position into our own model.
  void _onPositionReceived(Position position) =>
      _controller.add(_toPoint(position));

  static LocationPoint _toPoint(Position position) => LocationPoint(
    latitude: position.latitude,
    longitude: position.longitude,
    altitude: position.altitude,
    speed: position.speed,
    bearing: position.heading,
    bearingAccuracy: position.headingAccuracy,
    accuracy: position.accuracy,
    verticalAccuracy: position.altitudeAccuracy,
    speedAccuracy: position.speedAccuracy,
    timestamp: position.timestamp,
  );

  /// One fix, or null if the platform cannot produce one in reasonable time.
  ///
  /// **Bounded on purpose, and this is the fix for the Android launch hang.**
  /// `Geolocator.getCurrentPosition` applies a timeout only when it is handed
  /// a `timeLimit` — see `geolocator_android.dart`, which reads
  /// `locationSettings.timeLimit` and calls `.timeout()` on the platform
  /// future only `if (timeLimit != null)`. Without one the future completes
  /// when the platform delivers a fix, and never otherwise.
  ///
  /// That difference is invisible on iOS, which is why an unbounded call
  /// survived there: Core Location answers `requestLocation` from its cache
  /// almost immediately. Android's provider waits for a genuinely *fresh*
  /// fix, so indoors, on a cold GNSS chip, with location off, or on an
  /// emulator with no position set, the call simply never returns — and every
  /// caller awaiting it stops with it.
  ///
  /// [timeout] therefore bounds a wait that the platform API leaves unbounded.
  /// It is not "give up after a while and hope"; it is the limit the plugin
  /// requires a caller to supply.
  ///
  /// A stale fix beats no fix for everything that calls this: a map camera
  /// wants somewhere plausible to open, and a recording's first point is
  /// replaced by the stream's own fixes within seconds. Callers that need to
  /// know how good the answer is read `accuracy` and `timestamp` on the point.
  Future<LocationPoint?> getCurrentLocation({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final ready = await PermissionService().prepareForTracking();

    if (!ready) {
      return null;
    }

    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: timeout,
        ),
      );
      return _toPoint(position);
    } catch (_) {
      // Timed out, or the platform refused. Either way the question now is
      // whether there is an older answer, not whether this call succeeded.
    }

    try {
      final last = await Geolocator.getLastKnownPosition();
      return last == null ? null : _toPoint(last);
    } catch (_) {
      return null;
    }
  }
}
