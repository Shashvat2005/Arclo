import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/screens/trip_details/widgets/detail_section.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_detail_format.dart';
import 'package:car_tracker/services/trip/trip_segment_statistics.dart';
import 'package:flutter/material.dart';

/// How a journey was travelled, mode by mode.
///
/// One journey, several modes: a walk to the station, a train, a car at the
/// other end. The map above stays a single continuous route — this says how
/// portions of it were recorded, not that they were separate trips.
///
/// Hidden entirely for a single-mode journey. A "Travel modes" heading over
/// one row that repeats what the trip already says is clutter, and every trip
/// recorded before segments existed is that trip.
class TravelModeSection extends StatelessWidget {
  const TravelModeSection({super.key, required this.summaries});

  final List<SegmentSummary> summaries;

  static bool isWorthShowing(List<SegmentSummary> summaries) =>
      summaries.length > 1;

  @override
  Widget build(BuildContext context) {
    return DetailSection(
      title: 'Travel Modes',
      subtitle: _subtitle,
      child: Column(
        children: [
          for (var i = 0; i < summaries.length; i++) ...[
            if (i > 0) const DetailDivider(),
            _SegmentRow(summary: summaries[i]),
          ],
        ],
      ),
    );
  }

  /// The journey in one line: Walking → Train → Car.
  String get _subtitle =>
      summaries.map((s) => s.segment.travelMode.label).join(' → ');
}

class _SegmentRow extends StatelessWidget {
  const _SegmentRow({required this.summary});

  final SegmentSummary summary;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final mode = summary.segment.travelMode;

    return Semantics(
      label: [
        mode.label,
        '${TripDetailFormat.distanceValue(summary.distance)} kilometres',
        TripDetailFormat.duration(summary.duration),
      ].join(', '),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.tight),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: colors.brand.withValues(alpha: 0.12),
                borderRadius: AppRadii.smBR,
              ),
              child: Icon(
                mode.icon,
                size: AppSpacing.iconSm,
                color: colors.brand,
              ),
            ),
            const SizedBox(width: AppSpacing.buttonCardGap),
            Expanded(
              child: Text(
                mode.label,
                style: AppTypography.labelLarge.copyWith(
                  color: colors.textPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: AppSpacing.inline),
            // Wraps under itself at large text scales rather than pushing the
            // label off the row.
            Flexible(
              child: Text(
                '${TripDetailFormat.distanceValue(summary.distance)} km · '
                '${TripDetailFormat.duration(summary.duration)}',
                textAlign: TextAlign.right,
                style: AppTypography.bodySmall.copyWith(
                  color: colors.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
