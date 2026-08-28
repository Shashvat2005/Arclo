// lib/screens/trip_history/widgets/trip_card.dart

import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/shadows.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/screens/trip_details/trip_details_screen.dart';
import 'package:flutter/material.dart';

/// Marks a trip that was recorded while following a route.
///
/// Read from the trip's own type, never guessed from its name: somebody who
/// calls a drive "Navigate to the airport" has not used navigation, and
/// somebody who renames a navigation trip to "Tuesday" has not stopped
/// having used it.
class _NavBadge extends StatelessWidget {
  const _NavBadge({required this.colors});

  final AppColorsData colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: colors.brand.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppRadii.sm),
      ),
      child: Text(
        'NAV',
        style: AppTypography.labelSmall.copyWith(
          color: colors.brand,
          fontWeight: FontWeight.w800,
          fontSize: 9,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

/// The travel modes of a multi-mode journey, as a run of small icons.
///
/// A walk to the station, a train, a car at the other end is one journey and
/// gets one card — but it is a different kind of journey from a drive, and
/// this is the cheapest way to say so. Drawn only when there is more than one
/// mode: an icon on every card would be decoration rather than information.
class _ModeRun extends StatelessWidget {
  const _ModeRun({required this.modes, required this.colors});

  final List<TravelMode> modes;
  final AppColorsData colors;

  /// Enough to read a journey; beyond this the row starts competing with the
  /// trip's name for width.
  static const int _maxShown = 4;

  @override
  Widget build(BuildContext context) {
    final shown = modes.take(_maxShown).toList();

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < shown.length; i++) ...[
          if (i > 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: Icon(
                Icons.chevron_right_rounded,
                size: 11,
                color: colors.textTertiary,
              ),
            ),
          Icon(shown[i].icon, size: 13, color: colors.textSecondary),
        ],
        if (modes.length > _maxShown)
          Padding(
            padding: const EdgeInsets.only(left: 2),
            child: Text(
              '+${modes.length - _maxShown}',
              style: AppTypography.labelSmall.copyWith(
                color: colors.textTertiary,
                fontSize: 9,
              ),
            ),
          ),
      ],
    );
  }
}

/// A single trip row for the Trip History list.
class TripCard extends StatelessWidget {
  final Trip trip;

  /// Called after Trip Details closes, so metadata edits made there show up
  /// here without the user having to leave and come back.
  final VoidCallback? onReturn;

  /// The modes this journey was recorded under, in order.
  ///
  /// Empty for a single-mode journey and for every trip recorded before
  /// segments existed, both of which show nothing.
  final List<TravelMode> travelModes;

  const TripCard({
    super.key,
    required this.trip,
    this.onReturn,
    this.travelModes = const [],
  });

  bool get _isMultiMode => travelModes.length > 1;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final title = trip.name.trim().isNotEmpty
        ? trip.name.trim()
        : _TripFormat.date(trip.startTime ?? trip.createdAt);

    return Semantics(
      button: true,
      label: [
        'Trip $title',
        if (_isMultiMode) travelModes.map((m) => m.label).join(' then '),
        if (trip.isNavigation) 'navigation',
        if (trip.isFavorite) 'favorite',
      ].join(', '),
      child: Material(
        color: colors.surfaceBase,
        borderRadius: AppRadii.cardBR,
        elevation: 0,
        child: InkWell(
          borderRadius: AppRadii.cardBR,
          // Pushes onto the existing Navigator, so the shell stays mounted
          // beneath and popping returns to the Trips tab unchanged.
          onTap: () async {
            triggerHaptic(HapticType.lightImpact);
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => TripDetailsScreen(trip: trip),
              ),
            );
            onReturn?.call();
          },
          child: Container(
            decoration: BoxDecoration(
              borderRadius: AppRadii.cardBR,
              border: Border.all(color: colors.border, width: 1),
              boxShadow: AppShadows.level1,
            ),
            padding: AppSpacing.card,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _RouteThumbnail(colors: colors),
                const SizedBox(width: AppSpacing.buttonCardGap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              style: AppTypography.labelLarge.copyWith(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (_isMultiMode) ...[
                            const SizedBox(width: AppSpacing.inline),
                            _ModeRun(modes: travelModes, colors: colors),
                          ],
                          if (trip.isNavigation) ...[
                            const SizedBox(width: AppSpacing.inline),
                            _NavBadge(colors: colors),
                          ],
                          if (trip.isFavorite) ...[
                            const SizedBox(width: AppSpacing.inline),
                            Icon(
                              Icons.star_rounded,
                              size: AppSpacing.iconXs,
                              color: colors.warning,
                              semanticLabel: 'Favorite',
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: AppSpacing.inline),
                      _TripSubtitle(trip: trip, colors: colors),
                      const SizedBox(height: AppSpacing.buttonCardGap),
                      _StatsRow(trip: trip, colors: colors),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.inline),
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.inline),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    color: colors.textTertiary,
                    size: AppSpacing.iconMd,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact route icon on a soft brand tint.
class _RouteThumbnail extends StatelessWidget {
  final AppColorsData colors;

  const _RouteThumbnail({required this.colors});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: AppSpacing.avatarLg,
      height: AppSpacing.avatarLg,
      decoration: BoxDecoration(
        borderRadius: AppRadii.mdBR,
        color: colors.brandSoft,
      ),
      child: Center(
        child: Icon(
          Icons.route_rounded,
          color: colors.brand,
          size: AppSpacing.iconLg,
        ),
      ),
    );
  }
}

/// Secondary line: date + time of the trip, muted and single-line.
/// (No reverse-geocoded address available on the model, so we surface
/// the timestamp here instead of a start -> end route string.)
class _TripSubtitle extends StatelessWidget {
  final Trip trip;
  final AppColorsData colors;

  const _TripSubtitle({required this.trip, required this.colors});

  @override
  Widget build(BuildContext context) {
    final start = trip.startTime ?? trip.createdAt;
    final text = trip.endTime != null
        ? '${_TripFormat.date(start)} · ${_TripFormat.time(start)} – ${_TripFormat.time(trip.endTime!)}'
        : '${_TripFormat.date(start)} · ${_TripFormat.time(start)}';

    return Text(
      text,
      style: AppTypography.bodySmall.copyWith(
        color: colors.textSecondary,
        fontWeight: FontWeight.w500,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Distance / duration / average speed, with values emphasized in brand color.
/// All source fields are nullable on [Trip], so each stat falls back
/// to a placeholder rather than crashing or showing "0".
class _StatsRow extends StatelessWidget {
  final Trip trip;
  final AppColorsData colors;

  const _StatsRow({required this.trip, required this.colors});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppSpacing.tight,
      runSpacing: AppSpacing.xs,
      children: [
        _StatChip(
          icon: Icons.straighten_rounded,
          label: 'Distance',
          value: _TripFormat.distance(trip.totalDistance),
          colors: colors,
        ),
        _StatChip(
          icon: Icons.schedule_rounded,
          label: 'Duration',
          value: _TripFormat.duration(trip.totalDuration),
          colors: colors,
        ),
        _StatChip(
          icon: Icons.speed_rounded,
          label: 'Average speed',
          value: _TripFormat.speed(trip.averageSpeed),
          colors: colors,
        ),
      ],
    );
  }
}

/// A single icon + value pair, value styled in the brand color.
class _StatChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final AppColorsData colors;

  const _StatChip({
    required this.icon,
    required this.label,
    required this.value,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label: $value',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: AppSpacing.iconXs, color: colors.textTertiary),
          const SizedBox(width: AppSpacing.inline),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                maxLines: 1,
                softWrap: false,
                style: AppTypography.labelMedium.copyWith(
                  color: colors.brand,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Formatting helpers that translate raw [Trip] fields (meters, seconds,
/// m/s, epoch-based [DateTime]s) into display-ready strings, with a
/// consistent placeholder for null/unavailable data.
abstract final class _TripFormat {
  static const String _placeholder = '--';
  static const List<String> _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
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
