import 'package:car_tracker/core/navigation/navigation_state.dart';
import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/screens/home/navigation/maneuver_icon.dart';
import 'package:car_tracker/screens/home/navigation/navigation_format.dart';
import 'package:flutter/material.dart';

/// The guidance card, at the bottom of Navigation.
///
/// Deliberately not the Tracker stats card. While driving, the only things
/// that matter are the next turn, how far away it is, and when this ends —
/// maximum speed, elevation and stop counts are things to read afterwards,
/// and putting them here would bury the one line the driver actually needs.
///
/// Five figures, in two tiers: the maneuver large enough to read at a glance,
/// and the journey totals underneath.
class NavigationCard extends StatelessWidget {
  const NavigationCard({
    super.key,
    required this.session,
    required this.now,
    this.onStop,
  });

  final NavigationSession session;

  /// Passed in rather than read from the clock, so the arrival time is
  /// stable within a frame and testable outside one.
  final DateTime now;

  final VoidCallback? onStop;

  @override
  Widget build(BuildContext context) {
    final palette = MapControlPalette.of(context);
    final progress = session.progress;
    final maneuver = progress?.nextManeuver;

    final arrived = session.phase == NavigationPhase.arrived;
    final rerouting = session.phase == NavigationPhase.rerouting;

    return Semantics(
      container: true,
      label: _announcement(arrived: arrived, rerouting: rerouting),
      excludeSemantics: true,
      child: TranslucentSurface(
        material: TranslucentMaterial.thick,
        borderRadius: AppRadii.cardBR,
        child: Container(
          decoration: BoxDecoration(
            color: palette.background,
            borderRadius: AppRadii.cardBR,
            border: Border.all(color: palette.border),
            boxShadow: [
              BoxShadow(
                color: palette.shadow,
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (rerouting)
                _Banner(
                  palette: palette,
                  icon: Icons.autorenew_rounded,
                  text: 'Recalculating route…',
                )
              else if (arrived)
                _Banner(
                  palette: palette,
                  icon: Icons.flag_rounded,
                  text: 'You have arrived',
                )
              else if (maneuver != null)
                _Maneuver(
                  palette: palette,
                  icon: ManeuverIcon.forManeuver(maneuver),
                  headline: maneuver.shortInstruction,
                  street: maneuver.streetName,
                  distance: NavigationFormat.distance(
                    progress!.distanceToManeuver,
                  ),
                )
              else
                _Banner(
                  palette: palette,
                  icon: Icons.navigation_rounded,
                  text: 'Following the route',
                ),

              const SizedBox(height: AppSpacing.md),
              Divider(height: 1, color: palette.border),
              const SizedBox(height: AppSpacing.buttonCardGap),

              _Totals(palette: palette, session: session, now: now),

              if (onStop != null) ...[
                const SizedBox(height: AppSpacing.buttonCardGap),
                SpringButton(
                  onPressed: onStop,
                  label: arrived ? 'Finish' : 'End Navigation',
                  variant: arrived
                      ? SpringButtonVariant.primary
                      : SpringButtonVariant.secondary,
                  fullWidth: true,
                  hapticType: HapticType.warning,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// One sentence for a screen reader, in the order a driver needs it.
  String _announcement({required bool arrived, required bool rerouting}) {
    if (arrived) return 'You have arrived at your destination';
    if (rerouting) return 'Recalculating route';

    final progress = session.progress;
    final maneuver = progress?.nextManeuver;

    final parts = <String>[
      if (maneuver != null)
        '${maneuver.shortInstruction} in '
            '${NavigationFormat.distance(progress!.distanceToManeuver)}',
      if (maneuver?.streetName != null) 'onto ${maneuver!.streetName}',
      if (progress != null) ...[
        '${NavigationFormat.duration(progress.remainingDuration)} remaining',
        '${NavigationFormat.distance(progress.remainingDistance)} to go',
        'arriving at ${NavigationFormat.clock(progress.arrivalFrom(now))}',
      ],
    ];

    return parts.isEmpty ? 'Navigating' : parts.join(', ');
  }
}

class _Maneuver extends StatelessWidget {
  const _Maneuver({
    required this.palette,
    required this.icon,
    required this.headline,
    required this.street,
    required this.distance,
  });

  final MapControlPalette palette;
  final IconData icon;
  final String headline;
  final String? street;
  final String distance;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: AppSpacing.iconXl, color: palette.foreground),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                headline,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.headlineMedium.copyWith(
                  color: palette.foreground,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                distance,
                style: AppTypography.headlineSmall.copyWith(
                  color: palette.foreground,
                ),
              ),
              if (street != null && street!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  street!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodySmall.copyWith(
                    color: palette.foregroundMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.palette,
    required this.icon,
    required this.text,
  });

  final MapControlPalette palette;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: AppSpacing.iconLg, color: palette.foreground),
        const SizedBox(width: AppSpacing.buttonCardGap),
        Expanded(
          child: Text(
            text,
            maxLines: 2,
            style: AppTypography.headlineSmall.copyWith(
              color: palette.foreground,
            ),
          ),
        ),
      ],
    );
  }
}

/// Time left, distance left, and when this ends.
class _Totals extends StatelessWidget {
  const _Totals({
    required this.palette,
    required this.session,
    required this.now,
  });

  final MapControlPalette palette;
  final NavigationSession session;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final progress = session.progress;

    final duration = progress == null
        ? '—'
        : NavigationFormat.duration(progress.remainingDuration);
    final distance = progress == null
        ? '—'
        : NavigationFormat.distance(progress.remainingDistance);
    final eta = progress == null
        ? '—'
        : NavigationFormat.clock(progress.arrivalFrom(now));

    // Wrapped rather than a fixed Row: at 2.0x these three figures do not fit
    // across a narrow phone, and wrapping is better than truncating any of
    // them — each one is the answer to a different question.
    return Wrap(
      spacing: AppSpacing.lg,
      runSpacing: AppSpacing.tight,
      children: [
        _Figure(palette: palette, value: duration, caption: 'Remaining'),
        _Figure(palette: palette, value: distance, caption: 'Distance'),
        _Figure(palette: palette, value: eta, caption: 'Arrival'),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({
    required this.palette,
    required this.value,
    required this.caption,
  });

  final MapControlPalette palette;
  final String value;
  final String caption;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: AppTypography.labelLarge.copyWith(color: palette.foreground),
        ),
        Text(
          caption,
          style: AppTypography.labelSmall.copyWith(
            color: palette.foregroundMuted,
          ),
        ),
      ],
    );
  }
}
