import 'package:car_tracker/models/trip.dart';
import 'package:flutter/material.dart';

class TripSummaryCard extends StatelessWidget {
  final List<Trip> trips;

  const TripSummaryCard({super.key, required this.trips});

  static const Color _accentDeep = Color(0xFF1E3A8A);

  double get _totalDistance {
    return trips.fold<double>(
      0.0,
      (sum, trip) => sum + (trip.totalDistance ?? 0.0),
    );
  }

  double get _totalDrivingSeconds {
    return trips.fold<double>(
      0.0,
      (sum, trip) => sum + (trip.movingDuration ?? 0.0),
    );
  }

  Duration get _totalDrivingTime =>
      Duration(seconds: _totalDrivingSeconds.round());

  double get _maxSpeed {
    if (trips.isEmpty) return 0;

    return trips.fold<double>(
      0.0,
      (max, trip) =>
          trip.maxSpeed != null && trip.maxSpeed! > max ? trip.maxSpeed! : max,
    );
  }

  String get _distanceText {
    final km = _totalDistance / 1000.0;

    return km >= 100
        ? '${km.toStringAsFixed(0)} km'
        : '${km.toStringAsFixed(1)} km';
  }

  String get _drivingTimeText {
    final duration = _totalDrivingTime;

    final hours = duration.inHours;
    final minutes = duration.inMinutes % 60;

    if (hours == 0) {
      return '${minutes} min';
    }

    return '${hours}h ${minutes}m';
  }

  String get _maxSpeedText {
    final kmh = _maxSpeed * 3.6; // Stored as m/s

    return '${kmh.toStringAsFixed(0)} km/h';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = _SummaryColors.of(isDark);

    return Container(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors.cardGradient,
        ),
        boxShadow: [
          BoxShadow(
            color: _accentDeep.withOpacity(isDark ? 0.45 : 0.28),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Subtle decorative circles for automotive/premium texture.
          Positioned(
            right: -30,
            top: -30,
            child: _GlassCircle(size: 140, opacity: colors.decorOpacity),
          ),
          Positioned(
            right: 40,
            bottom: -50,
            child: _GlassCircle(size: 90, opacity: colors.decorOpacity * 0.7),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _OverviewLabel(colors: colors),
              const SizedBox(height: 18),
              _HeroMetric(value: trips.length.toString(), colors: colors),
              const SizedBox(height: 22),
              _Divider(color: colors.dividerColor),
              const SizedBox(height: 18),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    flex: 1,
                    child: _SecondaryStat(
                      icon: Icons.route_outlined,
                      value: _distanceText,
                      label: 'Distance',
                      colors: colors,
                    ),
                  ),
                  _VerticalDivider(color: colors.dividerColor),
                  Flexible(
                    flex: 1,
                    child: _SecondaryStat(
                      icon: Icons.schedule_outlined,
                      value: _drivingTimeText,
                      label: 'Driving Time',
                      colors: colors,
                    ),
                  ),
                  _VerticalDivider(color: colors.dividerColor),
                  Flexible(
                    flex: 1,
                    child: _SecondaryStat(
                      icon: Icons.speed_rounded,
                      value: _maxSpeedText,
                      label: 'Max Speed',
                      colors: colors,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Small caps overline label at the top of the card ("Overview").
class _OverviewLabel extends StatelessWidget {
  final _SummaryColors colors;

  const _OverviewLabel({required this.colors});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          Icons.directions_car_filled_rounded,
          size: 15,
          color: colors.subtitle,
        ),
        const SizedBox(width: 6),
        Text(
          'OVERVIEW',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.4,
            color: colors.subtitle,
          ),
        ),
      ],
    );
  }
}

/// The primary, oversized metric: total number of trips.
class _HeroMetric extends StatelessWidget {
  final String value;
  final _SummaryColors colors;

  const _HeroMetric({required this.value, required this.colors});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(scale: animation, child: child),
          ),
          child: Text(
            value,
            key: ValueKey<String>(value),
            style: TextStyle(
              fontSize: 56,
              fontWeight: FontWeight.w800,
              height: 1.0,
              letterSpacing: -1.5,
              color: colors.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            value == '1' ? 'Trip' : 'Trips',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: colors.subtitle,
            ),
          ),
        ),
      ],
    );
  }
}

/// A secondary supporting stat (distance / driving time / max speed).
///
/// Uses [FittedBox] so longer values (e.g. "142 km/h") scale down to fit
/// their column instead of overflowing or being clipped by ellipsis.
class _SecondaryStat extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final _SummaryColors colors;

  const _SecondaryStat({
    required this.icon,
    required this.value,
    required this.label,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 17, color: colors.subtitle),
        const SizedBox(height: 8),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          transitionBuilder: (child, animation) =>
              FadeTransition(opacity: animation, child: child),
          child: FittedBox(
            key: ValueKey<String>(value),
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
                letterSpacing: -0.2,
              ),
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: colors.subtitle,
          ),
        ),
      ],
    );
  }
}

/// Soft translucent circle used purely as background texture.
class _GlassCircle extends StatelessWidget {
  final double size;
  final double opacity;

  const _GlassCircle({required this.size, required this.opacity});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withOpacity(opacity),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  final Color color;

  const _Divider({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(height: 1, color: color);
  }
}

class _VerticalDivider extends StatelessWidget {
  final Color color;

  const _VerticalDivider({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 40,
      margin: const EdgeInsets.symmetric(horizontal: 10),
      color: color,
    );
  }
}

/// Centralized color tokens so light/dark handling stays in one place.
/// The card itself always uses a blue-and-white palette; only the depth
/// of the blue gradient shifts between themes.
class _SummaryColors {
  final Color textPrimary;
  final Color subtitle;
  final Color dividerColor;
  final double decorOpacity;
  final List<Color> cardGradient;

  const _SummaryColors._({
    required this.textPrimary,
    required this.subtitle,
    required this.dividerColor,
    required this.decorOpacity,
    required this.cardGradient,
  });

  factory _SummaryColors.of(bool isDark) {
    if (isDark) {
      return const _SummaryColors._(
        textPrimary: Colors.white,
        subtitle: Color(0xCCFFFFFF), // white ~80%
        dividerColor: Color(0x33FFFFFF),
        decorOpacity: 0.05,
        cardGradient: [
          Color(0xFF16213E), // deep navy
          Color(0xFF1E3A8A), // accent-deep
        ],
      );
    }
    return const _SummaryColors._(
      textPrimary: Colors.white,
      subtitle: Color(0xE6FFFFFF), // white ~90%
      dividerColor: Color(0x33FFFFFF),
      decorOpacity: 0.10,
      cardGradient: [
        Color(0xFF3B82F6), // lighter blue
        Color(0xFF2563EB), // accent
      ],
    );
  }
}
