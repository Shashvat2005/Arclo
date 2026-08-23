import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/screens/home/navigation/navigation_format.dart';
import 'package:flutter/material.dart';

/// The speed-limit disc, and the current speed beside it.
///
/// Shown **only** where the routing data actually carried a limit. A speed
/// limit is the one number on this screen a driver might be fined for
/// trusting, so it is never inferred from the road class, never carried over
/// from the last segment that had one, and never defaulted. No data, no disc.
class SpeedLimitBadge extends StatelessWidget {
  const SpeedLimitBadge({
    super.key,
    required this.currentSpeed,
    this.speedLimit,
  });

  /// Metres per second, from the same fix the recorder saw.
  final double currentSpeed;

  /// Metres per second, or null when nothing reported one.
  final double? speedLimit;

  @override
  Widget build(BuildContext context) {
    final palette = MapControlPalette.of(context);
    final limit = speedLimit;

    return Semantics(
      container: true,
      label: limit == null
          ? 'Current speed ${NavigationFormat.speedKmh(currentSpeed)} '
                'kilometres per hour'
          : 'Speed limit ${NavigationFormat.speedKmh(limit)} kilometres per '
                'hour. Current speed '
                '${NavigationFormat.speedKmh(currentSpeed)}',
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (limit != null) _Disc(limit: limit),
          if (limit != null) const SizedBox(height: 6),
          _Current(palette: palette, speed: currentSpeed),
        ],
      ),
    );
  }
}

/// The red-ringed disc, drawn to the shape people recognise.
///
/// The one place in the app that does not take its colours from the map
/// contrast system, and deliberately: a speed limit sign is red on white
/// everywhere it is used, and restyling it to suit a dark basemap would make
/// it read as decoration rather than as a sign.
class _Disc extends StatelessWidget {
  const _Disc({required this.limit});

  final double limit;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 46,
      height: 46,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: const Color(0xFFD92B2B), width: 5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: FittedBox(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Text(
            NavigationFormat.speedKmh(limit),
            style: AppTypography.labelLarge.copyWith(
              color: const Color(0xFF111318),
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

class _Current extends StatelessWidget {
  const _Current({required this.palette, required this.speed});

  final MapControlPalette palette;
  final double speed;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            NavigationFormat.speedKmh(speed),
            style: AppTypography.labelMedium.copyWith(
              color: palette.foreground,
            ),
          ),
          const SizedBox(width: 3),
          Text(
            'km/h',
            style: AppTypography.labelSmall.copyWith(
              color: palette.foregroundMuted,
            ),
          ),
        ],
      ),
    );
  }
}
