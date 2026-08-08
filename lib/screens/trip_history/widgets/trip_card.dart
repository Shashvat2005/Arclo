// lib/screens/trip_history/widgets/trip_card.dart

import 'package:car_tracker/models/trip.dart';
import 'package:flutter/material.dart';

/// A single trip row for the Trip History list.
class TripCard extends StatelessWidget {
  final Trip trip;

  const TripCard({super.key, required this.trip});

  static const Color _accent = Color(0xFF2563EB);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = _TripCardColors.of(isDark);

    return Material(
      color: colors.cardColor,
      borderRadius: BorderRadius.circular(20),
      elevation: 0,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () {
          // Navigation placeholder
        },
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: colors.borderColor, width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(isDark ? 0.2 : 0.04),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _RouteThumbnail(colors: colors, accent: _accent),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _TripTitle(trip: trip, colors: colors),
                    const SizedBox(height: 3),
                    _TripSubtitle(trip: trip, colors: colors),
                    const SizedBox(height: 12),
                    _StatsRow(trip: trip, colors: colors, accent: _accent),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Icon(
                  Icons.chevron_right_rounded,
                  color: colors.subtitle,
                  size: 22,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact route icon in a light blue tint.
class _RouteThumbnail extends StatelessWidget {
  final _TripCardColors colors;
  final Color accent;

  const _RouteThumbnail({required this.colors, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: accent.withOpacity(colors.isDark ? 0.16 : 0.09),
      ),
      child: Center(
        child: Icon(Icons.route_rounded, color: accent, size: 24),
      ),
    );
  }
}

/// Primary line: the user-defined trip name, falling back to a
/// formatted date if the name is empty.
class _TripTitle extends StatelessWidget {
  final Trip trip;
  final _TripCardColors colors;

  const _TripTitle({required this.trip, required this.colors});

  @override
  Widget build(BuildContext context) {
    final title = trip.name.trim().isNotEmpty
        ? trip.name.trim()
        : _TripFormat.date(trip.startTime ?? trip.createdAt);

    return Text(
      title,
      style: TextStyle(
        fontSize: 15.5,
        fontWeight: FontWeight.w700,
        color: colors.textPrimary,
        letterSpacing: -0.2,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Secondary line: date + time of the trip, muted and single-line.
/// (No reverse-geocoded address available on the model, so we surface
/// the timestamp here instead of a start -> end route string.)
class _TripSubtitle extends StatelessWidget {
  final Trip trip;
  final _TripCardColors colors;

  const _TripSubtitle({required this.trip, required this.colors});

  @override
  Widget build(BuildContext context) {
    final start = trip.startTime ?? trip.createdAt;
    final text = trip.endTime != null
        ? '${_TripFormat.date(start)} · ${_TripFormat.time(start)} – ${_TripFormat.time(trip.endTime!)}'
        : '${_TripFormat.date(start)} · ${_TripFormat.time(start)}';

    return Text(
      text,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: colors.subtitle,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Distance / duration / max speed, with values emphasized in blue.
/// All source fields are nullable on [Trip], so each stat falls back
/// to a placeholder rather than crashing or showing "0".
class _StatsRow extends StatelessWidget {
  final Trip trip;
  final _TripCardColors colors;
  final Color accent;

  const _StatsRow({
    required this.trip,
    required this.colors,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _StatChip(
          icon: Icons.straighten_rounded,
          value: _TripFormat.distance(trip.totalDistance),
          colors: colors,
          accent: accent,
        ),
        const SizedBox(width: 14),
        _StatChip(
          icon: Icons.schedule_rounded,
          value: _TripFormat.duration(trip.totalDuration),
          colors: colors,
          accent: accent,
        ),
        const SizedBox(width: 14),
        Flexible(
          child: _StatChip(
            icon: Icons.speed_rounded,
            value: _TripFormat.speed(trip.averageSpeed),
            colors: colors,
            accent: accent,
          ),
        ),
      ],
    );
  }
}

/// A single icon + value pair, value styled in the accent color.
class _StatChip extends StatelessWidget {
  final IconData icon;
  final String value;
  final _TripCardColors colors;
  final Color accent;

  const _StatChip({
    required this.icon,
    required this.value,
    required this.colors,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: colors.subtitle),
        const SizedBox(width: 4),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Formatting helpers that translate raw [Trip] fields (meters, seconds,
/// m/s, epoch-based [DateTime]s) into display-ready strings, with a
/// consistent placeholder for null/unavailable data.
abstract final class _TripFormat {
  static const String _placeholder = '--';
  static const List<String> _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static String date(DateTime date) {
    return '${_months[date.month - 1]} ${date.day}';
  }

  static String time(DateTime date) {
    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final minute = date.minute.toString().padLeft(2, '0');
    final period = date.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $period';
  }

  /// [meters] -> "x.x km"
  static String distance(double? meters) {
    if (meters == null) return _placeholder;
    final km = meters / 1000;
    return '${km.toStringAsFixed(1)} km';
  }

  /// [seconds] -> "xh ym" or "ym"
  static String duration(double? seconds) {
    if (seconds == null) return _placeholder;
    final total = Duration(seconds: seconds.round());
    final hours = total.inHours;
    final minutes = total.inMinutes.remainder(60);
    if (hours > 0) return '${hours}h ${minutes}m';
    return '${minutes}m';
  }

  /// [metersPerSecond] -> "xx km/h"
  static String speed(double? metersPerSecond) {
    if (metersPerSecond == null) return _placeholder;
    final kmh = metersPerSecond * 3.6;
    return '${kmh.toStringAsFixed(0)} km/h';
  }
}

/// Centralized color tokens for light/dark handling.
class _TripCardColors {
  final bool isDark;
  final Color cardColor;
  final Color borderColor;
  final Color textPrimary;
  final Color subtitle;

  const _TripCardColors._({
    required this.isDark,
    required this.cardColor,
    required this.borderColor,
    required this.textPrimary,
    required this.subtitle,
  });

  factory _TripCardColors.of(bool isDark) {
    if (isDark) {
      return const _TripCardColors._(
        isDark: true,
        cardColor: Color(0xFF1C1C1E),
        borderColor: Color(0x14FFFFFF),
        textPrimary: Colors.white,
        subtitle: Colors.white60,
      );
    }
    return _TripCardColors._(
      isDark: false,
      cardColor: Colors.white,
      borderColor: Colors.black.withOpacity(0.05),
      textPrimary: const Color(0xFF111318),
      subtitle: Colors.black54,
    );
  }
}