import 'package:car_tracker/core/location/location_filter.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

/// How the user is travelling.
///
/// Not cosmetic. A pedestrian and a train are both "moving", but almost
/// nothing else about them is the same: 3 m in ten seconds is a real walk and
/// an impossible drive, while 80 m/s is a normal train and an impossible
/// bicycle. The recording pipeline has to be told which it is looking at, or
/// it applies car assumptions to everything — which is what it did before.
///
/// Deliberately independent of Tracker/Navigation mode. That selector says
/// what the *map* is for; this says what the *vehicle* is. All eight
/// combinations are meaningful.
enum TravelMode {
  walking(
    label: 'Walking',
    shortLabel: 'Walk',
    icon: Icons.directions_walk_rounded,
    description: 'Pedestrian pace. Records short movements a car would ignore.',
    profile: TravelProfile(
      maxSpeed: 8.0,
      movementScale: 0.6,
      impliedSpeedSlack: 1.5,
      stationarySpeed: 0.3,
      movingSpeed: 0.8,
      minimumDriftTolerance: 10,
      minimumBearingSpeed: 0.7,
      activityType: ActivityType.fitness,
    ),
  ),

  cycling(
    label: 'Cycling',
    shortLabel: 'Bike',
    icon: Icons.directions_bike_rounded,
    description: 'Faster than walking, still sensitive to short movements.',
    profile: TravelProfile(
      maxSpeed: 22.0,
      movementScale: 0.8,
      impliedSpeedSlack: 3.0,
      stationarySpeed: 0.4,
      movingSpeed: 1.2,
      minimumDriftTolerance: 15,
      minimumBearingSpeed: 1.5,
      activityType: ActivityType.fitness,
    ),
  ),

  car(
    label: 'Car',
    shortLabel: 'Car',
    icon: Icons.directions_car_rounded,
    description: 'The default. Road speeds and driving stop behaviour.',
    profile: TravelProfile(
      maxSpeed: 70.0,
      movementScale: 1.0,
      impliedSpeedSlack: 5.0,
      stationarySpeed: 0.5,
      movingSpeed: 1.5,
      minimumDriftTolerance: 15,
      minimumBearingSpeed: 2.0,
      activityType: ActivityType.automotiveNavigation,
    ),
  ),

  train(
    label: 'Train',
    shortLabel: 'Train',
    icon: Icons.train_rounded,
    description: 'Tolerates rail speeds a car filter would reject as jumps.',
    profile: TravelProfile(
      maxSpeed: 100.0,
      movementScale: 1.0,
      impliedSpeedSlack: 8.0,
      stationarySpeed: 0.5,
      movingSpeed: 2.0,
      minimumDriftTolerance: 40,
      minimumBearingSpeed: 3.0,
      activityType: ActivityType.otherNavigation,
    ),
  );

  const TravelMode({
    required this.label,
    required this.shortLabel,
    required this.icon,
    required this.description,
    required this.profile,
  });

  /// Full name, for Settings and screen readers.
  final String label;

  /// What fits under an icon in the Home selector.
  final String shortLabel;

  final IconData icon;

  /// One line for the Settings picker.
  final String description;

  /// Everything the recording pipeline needs to know about this mode.
  final TravelProfile profile;

  /// What a screen reader announces for a segment in the selector.
  String semanticLabel({required bool isSelected}) =>
      'Travel mode, $label, ${isSelected ? 'selected' : 'not selected'}';

  /// Car, because this is a car tracker and every trip recorded before this
  /// existed was a drive.
  static const TravelMode defaultMode = TravelMode.car;

  static TravelMode fromName(String? name) => TravelMode.values.firstWhere(
    (mode) => mode.name == name,
    orElse: () => defaultMode,
  );

  /// Reads a stored value, keeping "never recorded" distinct from "car".
  ///
  /// Trips saved before travel modes existed have no mode at all. That is not
  /// the same fact as a trip explicitly recorded as a drive, even though both
  /// are presented the same way.
  static TravelMode? tryFromName(String? name) {
    if (name == null) return null;
    for (final mode in TravelMode.values) {
      if (mode.name == name) return mode;
    }
    return null;
  }
}

/// The parameters that genuinely differ between travel modes.
///
/// One table rather than conditionals spread through the pipeline, so the
/// whole configuration can be read — and reviewed — in one place.
///
/// Note what is *not* here: horizontal accuracy limits, the accuracy-movement
/// factor, and the user's automatic-stop duration. Those belong to the sensor,
/// the physics of GPS uncertainty, and the user respectively, and none of them
/// changes because the user got on a bicycle.
@immutable
class TravelProfile {
  const TravelProfile({
    required this.maxSpeed,
    required this.movementScale,
    required this.impliedSpeedSlack,
    required this.stationarySpeed,
    required this.movingSpeed,
    required this.minimumDriftTolerance,
    required this.minimumBearingSpeed,
    required this.activityType,
  });

  /// Absolute plausibility ceiling (m/s), for both the speed a fix reports and
  /// the speed its displacement implies.
  ///
  /// This is the one the car baseline gets wrong for the others in both
  /// directions: 70 m/s lets a "walk" teleport 700 m in ten seconds, and
  /// rejects a perfectly ordinary high-speed train.
  final double maxSpeed;

  /// Multiplier on the accuracy mode's minimum movement distance.
  ///
  /// A multiplier rather than a value, so the two settings compose instead of
  /// overriding each other: Battery Saving still takes coarser steps than
  /// Maximum, in every travel mode.
  final double movementScale;

  /// Slack in the implied-speed check (m/s).
  ///
  /// 5 m/s of slack is nothing against a car and is most of a walking pace,
  /// so leaving it at the car value would disable the check for pedestrians.
  final double impliedSpeedSlack;

  /// At or below this the vehicle counts as standing still (m/s).
  final double stationarySpeed;

  /// Above this it is definitely moving, and any stop candidate is abandoned
  /// (m/s). The gap between the two is the dead band that stops a jittery
  /// speed reading flapping the state.
  final double movingSpeed;

  /// How far a stopped vehicle may wander before it counts as movement (m).
  ///
  /// Largest for trains: a platform is long, and a station is a difficult
  /// place for GPS.
  final double minimumDriftTolerance;

  /// Below this speed the reported course is noise and the map holds its last
  /// bearing (m/s).
  ///
  /// The car value of 2 m/s is 7.2 km/h — above a walking pace, so a
  /// pedestrian would never have oriented the map at all.
  final double minimumBearingSpeed;

  /// What Core Location is told the device is doing.
  final ActivityType activityType;

  /// Applies this mode on top of the accuracy mode's filter settings.
  ///
  /// The accuracy mode decides how hard the sensor works and how much
  /// uncertainty is tolerated; this decides what counts as physically
  /// possible. Both survive.
  FilterSettings tune(FilterSettings base) {
    return base.copyWith(
      maxSpeed: maxSpeed,
      minMovementDistance: base.minMovementDistance * movementScale,
      impliedSpeedSlack: impliedSpeedSlack,
    );
  }
}
