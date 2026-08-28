import 'dart:io';

import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/design/brand/arclo_brand.dart';
import 'package:geolocator/geolocator.dart';

/// How hard the app asks the platform to work for a position.
///
/// These control the accuracy the app *requests* from Core Location, how often
/// it wants updates, and how strict the route filter is. They do not, and
/// cannot, select satellite constellations: GPS, GLONASS, Galileo, BeiDou,
/// QZSS and NavIC are part of the GNSS solution iOS computes internally, and
/// no public API exposes or chooses between them. Anything claiming otherwise
/// would be fiction.
enum LocationAccuracyMode {
  /// Coarser fixes, fewer of them. For long drives where battery matters more
  /// than a metre.
  batterySaving,

  /// A middle setting for everyday recording.
  balanced,

  /// The default. What the platform recommends for turn-by-turn use.
  navigation,

  /// Navigation-grade fixes with the loosest filtering, so the recording keeps
  /// as much detail as the sensor offers. Costs the most battery.
  maximum;

  String get label => switch (this) {
    LocationAccuracyMode.batterySaving => 'Battery Saving',
    LocationAccuracyMode.balanced => 'Balanced',
    LocationAccuracyMode.navigation => 'Navigation',
    LocationAccuracyMode.maximum => 'Maximum',
  };

  String get summary => switch (this) {
    LocationAccuracyMode.batterySaving =>
      'Fewer, coarser fixes. Longest battery life, least detail.',
    LocationAccuracyMode.balanced =>
      'Good detail for everyday drives without working the GPS hardest.',
    LocationAccuracyMode.navigation =>
      'The accuracy iOS recommends for driving. Recommended.',
    LocationAccuracyMode.maximum =>
      'Keeps every fix the sensor offers. Best detail, most battery.',
  };

  /// Accuracy asked of the platform. The platform decides what it can deliver;
  /// this is a request, not a guarantee.
  LocationAccuracy get requestedAccuracy => switch (this) {
    LocationAccuracyMode.batterySaving => LocationAccuracy.medium,
    LocationAccuracyMode.balanced => LocationAccuracy.high,
    LocationAccuracyMode.navigation => LocationAccuracy.bestForNavigation,
    LocationAccuracyMode.maximum => LocationAccuracy.bestForNavigation,
  };

  /// Metres of movement before the platform is asked to emit an update.
  ///
  /// Zero means "tell us everything", which the stricter modes rely on: stop
  /// detection needs fixes while the car is not moving, and a platform-level
  /// distance filter would suppress exactly those.
  int get platformDistanceFilter => switch (this) {
    LocationAccuracyMode.batterySaving => 10,
    LocationAccuracyMode.balanced => 0,
    LocationAccuracyMode.navigation => 0,
    LocationAccuracyMode.maximum => 0,
  };

  /// Android-only polling interval. iOS has no equivalent knob.
  Duration get androidInterval => switch (this) {
    LocationAccuracyMode.batterySaving => const Duration(seconds: 5),
    LocationAccuracyMode.balanced => const Duration(seconds: 2),
    LocationAccuracyMode.navigation => const Duration(seconds: 1),
    LocationAccuracyMode.maximum => const Duration(seconds: 1),
  };

  /// How strict the route filter is for this mode.
  ///
  /// Only route membership changes. Every mode still delivers every fix to
  /// stop detection and quality reporting.
  FilterSettings get filterSettings => switch (this) {
    LocationAccuracyMode.batterySaving => const FilterSettings(
      maxAccuracy: 40,
      minMovementDistance: 10,
    ),
    LocationAccuracyMode.balanced => const FilterSettings(
      maxAccuracy: 30,
      minMovementDistance: 5,
    ),
    LocationAccuracyMode.navigation => const FilterSettings(),
    LocationAccuracyMode.maximum => const FilterSettings(
      maxAccuracy: 50,
      minMovementDistance: 2,
      minTimeBetweenPoints: Duration(milliseconds: 250),
    ),
  };

  /// Platform settings for the position stream.
  ///
  /// [activityType] comes from the travel mode. It is a hint to Core Location
  /// about the kind of motion to expect, and it is the one platform-level knob
  /// that genuinely differs between walking and driving; everything else here
  /// is about how hard the sensor works, which is this mode's business rather
  /// than the travel mode's.
  LocationSettings platformSettings({
    String notificationTitle = Arclo.name,
    String notificationText = 'Tracking your trip',
    ActivityType activityType = ActivityType.automotiveNavigation,
  }) {
    if (Platform.isAndroid) {
      return AndroidSettings(
        accuracy: requestedAccuracy,
        distanceFilter: platformDistanceFilter,
        intervalDuration: androidInterval,
        foregroundNotificationConfig: ForegroundNotificationConfig(
          notificationTitle: notificationTitle,
          notificationText: notificationText,
        ),
      );
    }

    if (Platform.isIOS) {
      return AppleSettings(
        accuracy: requestedAccuracy,
        distanceFilter: platformDistanceFilter,
        // Core Location will otherwise pause updates when it decides the
        // device has stopped, which is precisely when a stop is forming.
        pauseLocationUpdatesAutomatically: false,
        activityType: activityType,
      );
    }

    return LocationSettings(
      accuracy: requestedAccuracy,
      distanceFilter: platformDistanceFilter,
    );
  }

  /// Platform settings for keeping the map's own-vehicle marker current while
  /// nothing is being recorded.
  ///
  /// Deliberately not one of the accuracy modes. Those answer "how hard should
  /// the sensor work for a *recording*", and every one of them is tuned for a
  /// trip that must not miss a fix — `bestForNavigation`, no distance filter,
  /// and Core Location forbidden from pausing itself, because the moment a car
  /// stops is the moment a stop is forming.
  ///
  /// None of that applies to a parked phone. All this has to support is a
  /// marker that keeps up with the user, so it asks for less accuracy, stays
  /// silent until they have actually moved a few metres, and lets the platform
  /// pause updates when the device is still. On Android it registers no
  /// foreground service, which is what stops an idle app holding the GPS — and
  /// posting a notification — in the background.
  static LocationSettings liveSettings({
    ActivityType activityType = ActivityType.other,
  }) {
    const accuracy = LocationAccuracy.high;
    const distanceFilter = 5;

    if (Platform.isAndroid) {
      return AndroidSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
        intervalDuration: const Duration(seconds: 3),
      );
    }

    if (Platform.isIOS) {
      return AppleSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
        pauseLocationUpdatesAutomatically: true,
        activityType: activityType,
      );
    }

    return const LocationSettings(
      accuracy: accuracy,
      distanceFilter: distanceFilter,
    );
  }

  static const LocationAccuracyMode defaultMode =
      LocationAccuracyMode.navigation;

  static LocationAccuracyMode fromName(String? name) {
    return LocationAccuracyMode.values.firstWhere(
      (mode) => mode.name == name,
      orElse: () => defaultMode,
    );
  }
}
