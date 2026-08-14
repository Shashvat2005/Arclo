import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:flutter/material.dart';

/// Aggregate statistics for the currently visible trips.
///
/// Deliberately keeps a brand-colored gradient rather than a neutral surface:
/// it is the one hero moment on the screen, and the hierarchy reads
/// hero metric -> supporting stats -> the trip list below.
class TripSummaryCard extends StatelessWidget {
  final List<Trip> trips;

  const TripSummaryCard({super.key, required this.trips});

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

  String get _distanceValue {
    final km = _totalDistance / 1000.0;
    return km >= 100 ? km.toStringAsFixed(0) : km.toStringAsFixed(1);
  }

  String get _drivingTimeValue {
    final duration = _totalDrivingTime;
    final hours = duration.inHours;
    final minutes = duration.inMinutes % 60;

    if (hours == 0) return '$minutes';
    return '${hours}h ${minutes}m';
  }

  String? get _drivingTimeUnit => _totalDrivingTime.inHours == 0 ? 'min' : null;

  String get _maxSpeedValue => (_maxSpeed * 3.6).toStringAsFixed(0);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);

    // Text always sits on the brand gradient, so it uses the on-brand token in
    // both themes rather than following the theme's regular text tokens.
    final onGradient = colors.textOnBrand;
    final onGradientMuted = onGradient.withValues(alpha: isDark ? 0.80 : 0.90);
    final dividerColor = onGradient.withValues(alpha: 0.20);

    final valueStyle = AppTypography.monoMedium.copyWith(color: onGradient);
    final labelStyle = AppTypography.labelSmall.copyWith(
      color: onGradientMuted,
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.md + AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        borderRadius: AppRadii.xxxlBR,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          // Dark mode runs deep navy -> blue so the card stays readable
          // against the near-black background.
          colors: isDark
              ? [colors.brandSoft, colors.brandPressed]
              : [colors.brand, colors.brandPressed],
        ),
        boxShadow: [
          BoxShadow(
            color: colors.brand.withValues(alpha: isDark ? 0.45 : 0.28),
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
            child: _GlassCircle(size: 140, opacity: isDark ? 0.05 : 0.10),
          ),
          Positioned(
            right: 40,
            bottom: -50,
            child: _GlassCircle(size: 90, opacity: isDark ? 0.035 : 0.07),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _OverviewLabel(color: onGradientMuted),
              const SizedBox(height: AppSpacing.md + 2),
              _HeroMetric(
                value: trips.length.toString(),
                color: onGradient,
                mutedColor: onGradientMuted,
              ),
              const SizedBox(height: AppSpacing.lg - 2),
              Container(height: 1, color: dividerColor),
              const SizedBox(height: AppSpacing.md + 2),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: _SummaryStat(
                      icon: Icons.route_outlined,
                      value: _distanceValue,
                      unit: 'km',
                      label: 'Distance',
                      iconColor: onGradientMuted,
                      valueStyle: valueStyle,
                      labelStyle: labelStyle,
                    ),
                  ),
                  _VerticalDivider(color: dividerColor),
                  Flexible(
                    child: _SummaryStat(
                      icon: Icons.schedule_outlined,
                      value: _drivingTimeValue,
                      unit: _drivingTimeUnit,
                      label: 'Driving Time',
                      iconColor: onGradientMuted,
                      valueStyle: valueStyle,
                      labelStyle: labelStyle,
                    ),
                  ),
                  _VerticalDivider(color: dividerColor),
                  Flexible(
                    child: _SummaryStat(
                      icon: Icons.speed_rounded,
                      value: _maxSpeedValue,
                      unit: 'km/h',
                      label: 'Max Speed',
                      iconColor: onGradientMuted,
                      valueStyle: valueStyle,
                      labelStyle: labelStyle,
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
  final Color color;

  const _OverviewLabel({required this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          Icons.directions_car_filled_rounded,
          size: AppSpacing.iconXs + 1,
          color: color,
        ),
        const SizedBox(width: AppSpacing.xs + 2),
        Text(
          'OVERVIEW',
          style: AppTypography.overline.copyWith(color: color),
        ),
      ],
    );
  }
}

/// The primary, oversized metric: total number of trips.
class _HeroMetric extends StatelessWidget {
  final String value;
  final Color color;
  final Color mutedColor;

  const _HeroMetric({
    required this.value,
    required this.color,
    required this.mutedColor,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final label = value == '1' ? 'Trip' : 'Trips';

    return Semantics(
      label: '$value ${label.toLowerCase()} in view',
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          AnimatedSwitcher(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 280),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(scale: animation, child: child),
            ),
            child: Text(
              value,
              key: ValueKey<String>(value),
              style: AppTypography.displayLarge.copyWith(color: color),
            ),
          ),
          const SizedBox(width: AppSpacing.sm + 2),
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Text(
              label,
              style: AppTypography.headlineSmall.copyWith(color: mutedColor),
            ),
          ),
        ],
      ),
    );
  }
}

/// A supporting stat, rendered with the design system's [LiveStat] so value
/// transitions and semantics stay consistent with the rest of the app.
///
/// [FittedBox] keeps long values (e.g. "142 km/h") inside their column instead
/// of overflowing; it only scales down, never up.
class _SummaryStat extends StatelessWidget {
  final IconData icon;
  final String value;
  final String? unit;
  final String label;
  final Color iconColor;
  final TextStyle valueStyle;
  final TextStyle labelStyle;

  const _SummaryStat({
    required this.icon,
    required this.value,
    required this.unit,
    required this.label,
    required this.iconColor,
    required this.valueStyle,
    required this.labelStyle,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: AppSpacing.iconSm - 1, color: iconColor),
        const SizedBox(height: AppSpacing.sm),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: LiveStat(
            value: value,
            unit: unit,
            label: label,
            variant: LiveStatVariant.secondary,
            valueStyle: valueStyle,
            unitStyle: labelStyle,
            labelStyle: labelStyle,
            semanticLabel: '$label: $value${unit != null ? ' $unit' : ''}',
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
        color: Colors.white.withValues(alpha: opacity),
      ),
    );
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
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.sm + 2),
      color: color,
    );
  }
}
