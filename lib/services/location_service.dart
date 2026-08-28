import 'dart:async';
import 'package:car_tracker/core/location/accuracy_mode.dart';
import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/services/permission_service.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:flutter/foundation.dart';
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
  TravelMode _travelMode = TravelMode.defaultMode;

  /// Stream of location updates.
  Stream<LocationPoint> get stream => _controller.stream;

  /// What the open stream is for, or null when nothing is open.
  LocationPurpose? get purpose => _purpose;

  /// The travel mode the open stream is configured for.
  ///
  /// Only the activity hint depends on it — everything else a travel profile
  /// decides is applied in-process — so this exists to let a test see that a
  /// reconfiguration actually took, which the hint itself cannot show off a
  /// device.
  @visibleForTesting
  TravelMode get configuredTravelMode => _travelMode;

  /// Starts, or upgrades to, the recording configuration.
  ///
  /// The platform configuration comes from the user's accuracy mode, plus the
  /// activity hint for how they are travelling. Note what it does not do: it
  /// never asks for a particular satellite constellation, because Core
  /// Location computes the GNSS solution itself and exposes no way to choose
  /// between GPS, GLONASS, Galileo and the rest.
  ///
  /// Still exactly one stream. [travelMode] configures the one that is opened;
  /// it never opens another. Calling it again with a different mode part-way
  /// through a journey reconfigures that stream in place — see [_open] — which
  /// is how the activity hint follows a mid-recording travel-mode change.
  Future<void> startTracking({
    TravelMode travelMode = TravelMode.defaultMode,
  }) => _open(LocationPurpose.recording, travelMode);

  /// Starts, or drops back to, the idle configuration.
  ///
  /// Called when the map wants to keep showing where the user is without a
  /// trip running. Safe to call while recording is in progress only in the
  /// sense that it will genuinely downgrade the sensor — callers decide
  /// whether that is what they want.
  Future<void> startLiveUpdates({
    TravelMode travelMode = TravelMode.defaultMode,
  }) => _open(LocationPurpose.live, travelMode);

  /// Opens the platform stream, replacing one already open if the
  /// configuration has changed.
  ///
  /// Replacing rather than layering matters: `getPositionStream` hands out a
  /// new platform subscription every time, and two of them means two sets of
  /// fixes for the same journey and twice the drain. The consumer-facing
  /// broadcast stream is untouched by the swap, so nobody has to resubscribe
  /// when a recording starts or ends.
  Future<void> _open(LocationPurpose purpose, TravelMode travelMode) async {
    if (_positionSubscription != null &&
        _purpose == purpose &&
        _travelMode == travelMode) {
      return;
    }

    // Built before the old stream is torn down, so a configuration this build
    // cannot express fails without having cost the caller the stream it had.
    final settings = switch (purpose) {
      LocationPurpose.recording => TrackingSettingsService
          .instance
          .cachedAccuracyMode
          .platformSettings(activityType: travelMode.profile.activityType),
      LocationPurpose.live => LocationAccuracyMode.liveSettings(
        activityType: travelMode.profile.activityType,
      ),
    };

    await _positionSubscription?.cancel();
    _positionSubscription = null;

    // Nothing is open from here until the new stream is listening, and the
    // state says so rather than optimistically naming the configuration that
    // was asked for. A caller whose reopen throws — a mid-journey travel-mode
    // change, most likely — has to be able to see that the recording now has
    // no sensor behind it, instead of a screen reporting business as usual.
    _purpose = null;

    final stream = Geolocator.getPositionStream(locationSettings: settings);

    _positionSubscription = stream.listen(
      _onPositionReceived,
      onError: (Object error, StackTrace stackTrace) {
        _controller.addError(error, stackTrace);
      },
    );

    // Recorded only once there is something to record. `_travelMode` in
    // particular stays on the last mode that actually opened, so the guard
    // above cannot mistake a failed attempt for a live stream and skip the
    // retry.
    _purpose = purpose;
    _travelMode = travelMode;
  }

  /// Stops listening to GPS updates.
  Future<void> stopTracking() async {
    await _positionSubscription?.cancel();
    _positionSubscription = null;
    _purpose = null;
  }

  /// Releases resources.
  Future<void> dispose() async {
    await stopTracking();
    await _controller.close();
  }

  /// Converts Position into our own model.
  void _onPositionReceived(Position position) => _controller.add(_toPoint(position));

  static LocationPoint _toPoint(Position position) => LocationPoint(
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
