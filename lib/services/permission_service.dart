import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

class PermissionService {
  /// Android lets recording continue if notifications are declined.
  Future<void> requestRecordingNotifications() async {
    if (!Platform.isAndroid) return;
    try {
      await const MethodChannel(
        'arclo/recording_permissions',
      ).invokeMethod<void>('requestNotifications');
    } on PlatformException {
      // Notification permission is optional for location recording.
    } on MissingPluginException {
      // Host tests and platforms without the Android activity.
    }
  }

  /// The permission request currently in flight, shared by every caller.
  ///
  /// Android allows exactly one permission dialog at a time, and the geolocator
  /// plugin keeps exactly one result callback for it: `PermissionManager`
  /// assigns `this.resultCallback` on each `requestPermissions` call, so a
  /// second overlapping request overwrites the first and the first future is
  /// never completed. Home starts `_loadCurrentLocation` and
  /// `_startLiveLocation` in the same frame and both ask, which on a first
  /// launch is precisely that overlap.
  ///
  /// Static because call sites construct `PermissionService()` fresh each
  /// time; per-instance state would not serialise anything. iOS tolerates the
  /// overlap, but sharing one answer is correct there too — the user is being
  /// asked one question and there is only one answer to it.
  static Future<bool>? _inFlight;

  /// Checks whether device location services are enabled.
  Future<bool> isLocationServiceEnabled() async {
    return await Geolocator.isLocationServiceEnabled();
  }

  /// Whether the app may use location, asking for it once if it has not.
  ///
  /// Returns false rather than throwing for every refusal — services off,
  /// denied, denied forever. Callers decide what to do about it; nothing here
  /// blocks waiting for a state the user has to change in Settings.
  Future<bool> prepareForTracking() {
    return _inFlight ??= _prepare().whenComplete(() => _inFlight = null);
  }

  Future<bool> _prepare() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return false;
    }

    LocationPermission permission = await Geolocator.checkPermission();

    // `deniedForever` is deliberately not re-requested: Android returns it
    // without showing a dialog, so asking again is a silent no-op rather than
    // a prompt. The user has to change it in Settings, and the screens that
    // care offer that.
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    return permission == LocationPermission.always ||
        permission == LocationPermission.whileInUse;
  }

  /// Whether location was refused in a way only Settings can undo.
  Future<bool> isPermanentlyDenied() async {
    return await Geolocator.checkPermission() ==
        LocationPermission.deniedForever;
  }

  Future<void> openLocationSettings() async {
    await Geolocator.openLocationSettings();
  }

  Future<void> openAppSettings() async {
    await Geolocator.openAppSettings();
  }

  /// Drops any shared in-flight request. Tests only.
  static void resetForTesting() => _inFlight = null;
}
