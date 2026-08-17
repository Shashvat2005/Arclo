import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/services/trip/trip_statistics_service.dart';
import 'package:flutter/material.dart';

/// What the user decided about an interrupted recording.
enum TripRecoveryChoice { resume, finish, discard }

/// Offers an interrupted recording back to the user.
///
/// Deliberately modal and deliberately unskippable-by-accident: the trip holds
/// distance the driver actually covered, so it is not finished or deleted
/// without a decision. Dismissing the sheet changes nothing and it returns
/// next launch.
Future<TripRecoveryChoice?> showTripRecoverySheet(
  BuildContext context, {
  required Trip trip,
  required List<LocationPoint> route,
}) {
  return showModalBottomSheet<TripRecoveryChoice>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    isScrollControlled: true,
    builder: (_) => _TripRecoverySheet(trip: trip, route: route),
  );
}

class _TripRecoverySheet extends StatelessWidget {
  const _TripRecoverySheet({required this.trip, required this.route});

  final Trip trip;
  final List<LocationPoint> route;

  /// What the recording actually got as far as.
  ///
  /// Measured from the stored points rather than from the trip row, which has
  /// no statistics yet — it never reached the code that writes them. Nothing
  /// here is estimated: if there is no route, the sheet says so instead of
  /// showing zeroes as though they were a result.
  ({String distance, String duration})? get _recorded {
    if (route.length < 2) return null;

    final statistics = TripStatisticsService().calculate(route);
    final elapsed = route.last.timestamp.difference(route.first.timestamp);

    final km = statistics.totalDistance / 1000;
    final hours = elapsed.inHours;
    final minutes = elapsed.inMinutes.remainder(60);

    return (
      distance: '${km.toStringAsFixed(1)} km',
      duration: hours > 0 ? '${hours}h ${minutes}m' : '$minutes min',
    );
  }

  String _startedAt() {
    final start = trip.startTime ?? trip.createdAt;
    final hour = start.hour % 12 == 0 ? 12 : start.hour % 12;
    final minute = start.minute.toString().padLeft(2, '0');
    return '$hour:$minute ${start.hour < 12 ? 'AM' : 'PM'}';
  }

  Future<void> _confirmDiscard(BuildContext context) async {
    final colors = AppColors.of(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.dialogBR),
        title: Text('Discard Trip', style: AppTypography.headlineSmall),
        content: Text(
          'This deletes the interrupted recording and everything it captured. '
          'This cannot be undone.',
          style: AppTypography.bodyMedium.copyWith(
            color: colors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text('Keep', style: AppTypography.labelLarge),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.textOnBrand,
              shape: const RoundedRectangleBorder(
                borderRadius: AppRadii.buttonBR,
              ),
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text('Discard', style: AppTypography.labelLarge),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;
    Navigator.pop(context, TripRecoveryChoice.discard);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final recorded = _recorded;

    return TranslucentSurface(
      material: TranslucentMaterial.thick,
      borderRadius: AppRadii.sheetBR,
      child: Container(
        color: colors.surfaceOverlay.withValues(alpha: 0.92),
        child: SafeArea(
          top: false,
          // Scrolls rather than overflowing: three buttons and two paragraphs
          // do not fit on a short phone at the largest text sizes.
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.buttonCardGap,
              AppSpacing.lg,
              AppSpacing.md,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.borderStrong,
                      borderRadius: BorderRadius.circular(AppRadii.sheetHandle),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Semantics(
                  header: true,
                  child: Text(
                    'Trip interrupted',
                    style: AppTypography.headlineLarge.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Your trip from ${_startedAt()} was interrupted before it '
                  'finished.',
                  style: AppTypography.bodyMedium.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                if (recorded != null)
                  Text(
                    '${recorded.distance}  ·  ${recorded.duration} recorded',
                    style: AppTypography.labelLarge.copyWith(
                      color: colors.textPrimary,
                    ),
                  )
                else
                  Text(
                    'No route was recorded before it stopped.',
                    style: AppTypography.labelLarge.copyWith(
                      color: colors.textTertiary,
                    ),
                  ),
                const SizedBox(height: AppSpacing.lg),
                // Resume is offered only when there is a recording worth
                // continuing; otherwise the honest choices are to close the
                // empty trip or throw it away.
                // No leading icons: three full-width buttons in a row of
                // their own read clearly from the labels, and an icon beside a
                // label is what pushes them past the edge of a narrow phone at
                // an accessibility text size.
                if (recorded != null) ...[
                  SpringButton(
                    onPressed: () =>
                        Navigator.pop(context, TripRecoveryChoice.resume),
                    label: 'Resume',
                    fullWidth: true,
                    semanticLabel: 'Resume this trip and keep recording it',
                    hapticType: HapticType.mediumImpact,
                  ),
                  const SizedBox(height: AppSpacing.buttonCardGap),
                  SpringButton(
                    onPressed: () =>
                        Navigator.pop(context, TripRecoveryChoice.finish),
                    label: 'Finish Trip',
                    variant: SpringButtonVariant.secondary,
                    fullWidth: true,
                    semanticLabel: 'Finish and save what was recorded',
                    hapticType: HapticType.lightImpact,
                  ),
                  const SizedBox(height: AppSpacing.buttonCardGap),
                ],
                SpringButton(
                  onPressed: () => _confirmDiscard(context),
                  label: 'Discard',
                  variant: SpringButtonVariant.destructive,
                  fullWidth: true,
                  semanticLabel: 'Discard this interrupted trip',
                  hapticType: HapticType.heavyImpact,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
